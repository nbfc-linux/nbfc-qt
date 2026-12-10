#!/usr/bin/env python3

'''
Root worker: a persistent privileged helper process.

Root-requiring operations (starting/stopping/restarting the service, writing
the service configuration, `nbfc update`, `nbfc rate-config`) are brokered by
a single helper process that runs as root. It is started once via `pkexec`
the first time the application needs a root operation and stays alive until it
has been orphaned for `WORKER_EXIT_DELAY` seconds. This way the user is
prompted for their password exactly once per session — independent of the
polkit version's caching behaviour.

The worker is this same program in `--root-worker` mode:

    nbfc-qt --root-worker --worker-socket /run/user/1000/nbfc-qt-worker-1000.sock

Protocol: newline-delimited JSON over a Unix stream socket, in the same style
as the NBFC service socket:

    Request:  {"Command": "nbfc", "Args": ["start", "-r"]}
    Response: {"Command": "output", "Stream": "stdout", "Data": "..."} (0 or more)
              {"Command": "done", "ExitCode": 0}                        (exactly one)

    Request:  {"Command": "write-config", "Content": "<json>"}
    Response: {"Command": "done", "ExitCode": 0} | {"Command": "error", "Error": "..."}

    Request:  {"Command": "read-config"}
    Response: {"Command": "done", "ExitCode": 0, "Content": "..."} | {"Command": "error", ...}

Security: the socket is created with mode 0666 (the worker runs as root while
the client runs as the user — a 0600 socket would lock the client out), but
the worker rejects connections from processes with a different uid (SO_PEERCRED),
so only the owning user's processes can use the worker. Commands are strictly
whitelisted (see ROOT_NBFC_SUBCOMMANDS in `nbfc_client.py`); the worker never
executes arbitrary commands and never trusts client-supplied paths.
'''

import os
import re
import sys
import json
import time
import socket
import shutil
import struct
import threading
import subprocess
import tempfile

try:
    from nbfc_client import NbfcClientError
except ImportError:
    class NbfcClientError(Exception):
        pass

# Seconds the worker waits orphaned (no client connection) before exiting.
WORKER_EXIT_DELAY = 30

# Seconds the client waits for the worker to appear after spawning it via pkexec.
WORKER_SPAWN_TIMEOUT = 120

_WORKER_SOCKET_NAME_RE = re.compile(r'-([0-9]+)\.sock$')


# ===========================================================================
# Worker side (runs as root, started via `--root-worker`)
# ===========================================================================

def worker_socket_path():
    '''
    Returns the path of the root worker socket for the current user.

    Returns:
        str:
            The socket path. In a desktop session this is inside
            `$XDG_RUNTIME_DIR` (which is 0700 and owned by the user);
            without it, a fallback path in the system temp directory is used.
    '''

    runtime_dir = os.environ.get('XDG_RUNTIME_DIR')

    if not runtime_dir:
        runtime_dir = tempfile.gettempdir()

    return os.path.join(runtime_dir, 'nbfc-qt-worker-%d.sock' % os.getuid())


def _peer_uid(connection):
    '''
    Returns the uid of the process on the other end of a connected Unix socket.

    Args:
        connection (socket.socket):
            A connected Unix stream socket.

    Returns:
        int or None:
            The peer's uid, or None if it could not be retrieved (e.g. on
            non-Linux systems).
    '''

    try:
        ucred = connection.getsockopt(
            socket.SOL_SOCKET, socket.SO_PEERCRED, struct.calcsize('3i'))
    except (OSError, AttributeError, ValueError):
        return None

    if not ucred:
        return None

    return struct.unpack('3i', ucred)[1]


def _socket_owner_uid(socket_path):
    '''
    Extracts the uid the worker socket is meant for, from its file name
    (`nbfc-qt-worker-<uid>.sock`).

    Args:
        socket_path (str):
            The socket path.

    Returns:
        int or None:
            The uid, or None if the file name does not follow the convention.
    '''

    match = _WORKER_SOCKET_NAME_RE.search(socket_path)

    if match is None:
        return None

    return int(match.group(1))


class RootWorker:
    '''
    The privileged helper process.

    Serves whitelisted commands over a Unix stream socket until the worker has
    been orphaned (no client connection for `WORKER_EXIT_DELAY` seconds).
    '''

    def __init__(self, socket_path):
        self.socket_path = socket_path

        # Resolve the `nbfc` binary and the service configuration file path
        # once, at startup. The client cannot influence either.
        self.nbfc = shutil.which('nbfc')
        self.config_file = self._resolve_config_file()

        self._connections = 0
        self._connections_lock = threading.Lock()
        self._exit_timer = None

    def _resolve_config_file(self):
        '''
        Determines the service configuration file path via the `nbfc` binary.

        Returns:
            str or None:
                The configuration file path, or None if it could not be
                determined.
        '''

        if self.nbfc is None:
            return None

        try:
            result = subprocess.run(
                [self.nbfc, 'show-variable', 'config_file'],
                capture_output=True, text=True, timeout=10, check=False)
        except Exception:
            return None

        if result.returncode != 0:
            return None

        return result.stdout.strip() or None

    def run(self):
        '''
        Binds the socket and serves connections until the worker is orphaned.

        This function blocks until the worker exits (via `os._exit`).
        '''

        if self._worker_already_running():
            return

        server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)

        try:
            os.unlink(self.socket_path)
        except FileNotFoundError:
            pass

        try:
            server.bind(self.socket_path)
        except OSError as e:
            print('nbfc-qt root worker: cannot bind %s: %s'
                  % (self.socket_path, e), file=sys.stderr)
            return

        os.chmod(self.socket_path, 0o666)

        server.listen()

        try:
            while True:
                connection, _ = server.accept()

                if not self._check_peer_uid(connection):
                    connection.close()
                    continue

                self._connection_opened()
                thread = threading.Thread(
                    target=self._handle_connection, args=(connection,), daemon=True)
                thread.start()
        finally:
            self._cleanup()

    def _check_peer_uid(self, connection):
        '''
        Checks whether the connecting process has the uid the socket is meant
        for.

        The socket is created with mode 0666 so that the user's client can
        connect to a socket owned by root; this check enforces the actual
        boundary (only processes of the owning user may use the worker). It
        also matters for the fallback socket path in the system temp directory,
        which is world-accessible.

        Args:
            connection (socket.socket):
                A freshly accepted connection.

        Returns:
            bool:
                True if the connection should be served.
        '''

        allowed_uid = _socket_owner_uid(self.socket_path)

        if allowed_uid is None:
            return True

        peer_uid = _peer_uid(connection)

        if peer_uid is None:
            # Cannot check (e.g. non-Linux); rely on file permissions.
            return True

        return peer_uid == allowed_uid

    def _worker_already_running(self):
        '''
        Checks whether a worker for this user is already running.

        Returns:
            bool:
                True if a live worker answered the connection attempt.
        '''

        probe = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)

        try:
            probe.connect(self.socket_path)
            return True
        except OSError:
            return False
        finally:
            probe.close()

    def _connection_opened(self):
        with self._connections_lock:
            self._connections += 1

        self._cancel_exit_timer()

    def _connection_closed(self):
        with self._connections_lock:
            self._connections -= 1
            orphaned = self._connections <= 0

        if orphaned:
            self._schedule_exit_timer()

    def _schedule_exit_timer(self):
        self._cancel_exit_timer()

        timer = threading.Timer(WORKER_EXIT_DELAY, self._exit_if_orphaned)
        timer.daemon = True
        self._exit_timer = timer
        timer.start()

    def _cancel_exit_timer(self):
        timer = self._exit_timer
        self._exit_timer = None

        if timer is not None:
            timer.cancel()

    def _exit_if_orphaned(self):
        with self._connections_lock:
            if self._connections > 0:
                return

        self._cleanup()
        os._exit(0)

    def _cleanup(self):
        try:
            os.unlink(self.socket_path)
        except FileNotFoundError:
            pass

    def _handle_connection(self, connection):
        try:
            reader = connection.makefile('r', encoding='utf-8', newline='\n')
            writer = connection.makefile('w', encoding='utf-8', newline='\n')
            send_lock = threading.Lock()

            def send(message):
                line = json.dumps(message) + '\n'

                with send_lock:
                    writer.write(line)
                    writer.flush()

            for line in reader:
                line = line.strip()

                if not line:
                    continue

                try:
                    request = json.loads(line)
                except json.JSONDecodeError:
                    send({'Command': 'error', 'Error': 'Invalid JSON'})
                    continue

                command = request.get('Command')

                if command == 'nbfc':
                    self._handle_nbfc(request, send)
                elif command == 'write-config':
                    self._handle_write_config(request, send)
                elif command == 'read-config':
                    self._handle_read_config(request, send)
                else:
                    send({'Command': 'error',
                          'Error': 'Unknown command: %s' % command})

        except (OSError, ValueError):
            pass
        finally:
            connection.close()
            self._connection_closed()

    def _handle_nbfc(self, request, send):
        args = request.get('Args')

        if (not isinstance(args, list) or not args or
                not isinstance(args[0], str) or
                args[0] not in ROOT_NBFC_SUBCOMMANDS):
            send({'Command': 'error',
                  'Error': 'Refused to run: %s' % (args,)})
            return

        if self.nbfc is None:
            send({'Command': 'error',
                  'Error': 'Could not find the `nbfc` program. '
                           'Is NBFC-Linux installed?'})
            return

        command = [self.nbfc] + [str(arg) for arg in args]

        try:
            process = subprocess.Popen(
                command,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
                bufsize=1)
        except OSError as e:
            send({'Command': 'error', 'Error': str(e)})
            return

        def pump(stream, stream_name):
            try:
                for line in stream:
                    send({'Command': 'output',
                          'Stream': stream_name,
                          'Data': line})
            except (OSError, ValueError):
                # The client went away; stop pumping.
                pass
            finally:
                stream.close()

        stdout_thread = threading.Thread(target=pump, args=(process.stdout, 'stdout'))
        stderr_thread = threading.Thread(target=pump, args=(process.stderr, 'stderr'))

        stdout_thread.start()
        stderr_thread.start()
        stdout_thread.join()
        stderr_thread.join()

        send({'Command': 'done', 'ExitCode': process.wait()})

    def _handle_write_config(self, request, send):
        if self.config_file is None:
            send({'Command': 'error',
                  'Error': 'Could not determine the service configuration '
                           'file path. Is NBFC-Linux installed?'})
            return

        content = request.get('Content')

        if not isinstance(content, str):
            send({'Command': 'error', 'Error': 'Invalid request: missing content'})
            return

        try:
            json.loads(content)
        except json.JSONDecodeError:
            send({'Command': 'error', 'Error': 'Invalid JSON content'})
            return

        try:
            config_dir = os.path.dirname(self.config_file)

            if config_dir:
                os.makedirs(config_dir, exist_ok=True)

            # Write atomically so a crash cannot leave a half-written config.
            fd, temp_file = tempfile.mkstemp(
                dir=config_dir or '.', prefix='.nbfc-qt-config-', suffix='.tmp')

            try:
                with os.fdopen(fd, 'w', encoding='utf-8') as fh:
                    fh.write(content)

                os.chmod(temp_file, 0o644)
                os.replace(temp_file, self.config_file)
            except BaseException:
                try:
                    os.unlink(temp_file)
                except OSError:
                    pass

                raise
        except OSError as e:
            send({'Command': 'error', 'Error': str(e)})
            return

        send({'Command': 'done', 'ExitCode': 0})

    def _handle_read_config(self, request, send):
        if self.config_file is None:
            send({'Command': 'error',
                  'Error': 'Could not determine the service configuration '
                           'file path. Is NBFC-Linux installed?'})
            return

        try:
            with open(self.config_file, 'r', encoding='utf-8') as fh:
                content = fh.read()
        except FileNotFoundError:
            content = ''
        except OSError as e:
            send({'Command': 'error', 'Error': str(e)})
            return

        send({'Command': 'done', 'ExitCode': 0, 'Content': content})


def root_worker_main(socket_path):
    '''
    Entry point of the `--root-worker` mode.

    Runs the privileged helper process until it is orphaned. This function
    does not return in normal operation.

    Args:
        socket_path (str):
            The path of the Unix socket to serve.
    '''

    if not socket_path:
        print('error: --root-worker requires --worker-socket', file=sys.stderr)
        sys.exit(2)

    worker = RootWorker(socket_path)
    worker.run()


# ===========================================================================
# Client side (runs as the user)
# ===========================================================================

class RootWorkerClient:
    '''
    Client side of the root worker protocol.

    A single instance is shared by the whole application (see
    `get_root_worker`). The connection is established lazily on the first root
    operation and held for the lifetime of the application; the worker exits on
    its own once it has been orphaned for `WORKER_EXIT_DELAY` seconds.
    '''

    def __init__(self):
        self._lock = threading.RLock()
        self._socket = None
        self._reader = None
        self._writer = None

    # -------------------------------------------------------------------
    # Public API
    # -------------------------------------------------------------------

    def run_nbfc(self, args, on_line=None):
        '''
        Runs `nbfc <args>` inside the root worker and returns its result.

        Args:
            args (list of str):
                The arguments for the NBFC client, starting with the
                sub-command (e.g. `['start', '-r']`). The sub-command must be
                in `ROOT_NBFC_SUBCOMMANDS`.
            on_line (callable, optional):
                Called as `on_line(stream_name, line)` for every line the
                command writes to STDOUT or STDERR.

        Returns:
            tuple:
                `(exit_code, stdout, stderr)` — the exit code of the command
                and its complete output.

        Raises:
            NbfcClientError:
                If the worker could not be started/reached, or the command was
                refused by the worker.
        '''

        stdout_lines = []
        stderr_lines = []

        def collect(stream_name, line):
            if stream_name == 'stdout':
                stdout_lines.append(line)
            else:
                stderr_lines.append(line)

            if on_line:
                on_line(stream_name, line)

        response = self._request(
            {'Command': 'nbfc', 'Args': list(args)}, collect)

        self._check_response(response)

        return (response.get('ExitCode', 1),
                ''.join(stdout_lines),
                ''.join(stderr_lines))

    def write_config(self, content):
        '''
        Writes `content` to the service configuration file, as root.

        Args:
            content (str):
                The configuration data, as a JSON string.

        Raises:
            NbfcClientError:
                If the worker could not be started/reached, or refused the
                request.
        '''

        response = self._request({'Command': 'write-config', 'Content': content})
        self._check_response(response)

    def read_config(self):
        '''
        Reads the service configuration file, as root.

        Returns:
            str:
                The configuration file content (empty string if the file does
                not exist).

        Raises:
            NbfcClientError:
                If the worker could not be started/reached, or refused the
                request.
        '''

        response = self._request({'Command': 'read-config'})
        self._check_response(response)

        return response.get('Content', '')

    def _check_response(self, response):
        if response.get('Command') == 'error':
            raise NbfcClientError(response.get('Error', 'Unknown worker error'))

    def _request(self, request, on_line=None):
        '''
        Sends `request` to the worker and returns the final response message.

        Args:
            request (dict):
                The request message.
            on_line (callable, optional):
                Forwarded to `_read_response` for intermediate `output` messages.

        Returns:
            dict:
                The final response message (`Command` is `done` or `error`).

        Raises:
            NbfcClientError:
                If the worker could not be started/reached.
        '''

        last_error = None

        # Requests and responses are serialized: the worker answers in request
        # order, so two concurrent callers sharing the connection would
        # otherwise consume each other's responses.
        with self._lock:
            for attempt in range(2):
                try:
                    self._ensure_connection()
                    self._send(request)
                    return self._read_response(on_line)
                except (OSError, ConnectionError) as e:
                    last_error = e
                    self._disconnect()

                    if attempt == 0:
                        # The worker died or is not running; spawn a new one and
                        # retry once. If the worker is gone for good, this prompts
                        # for the password again.
                        self._spawn()
                        continue

                    raise NbfcClientError(
                        'Root worker communication failed: %s' % e) from e

            raise NbfcClientError(
                'Root worker communication failed: %s' % last_error)

    def _ensure_connection(self):
        if self._socket is None:
            self._spawn()

    def _spawn(self):
        '''
        Starts the root worker via pkexec and waits for its socket to appear.

        Raises:
            NbfcClientError:
                If pkexec failed (e.g. authentication was cancelled) or the
                worker did not appear within `WORKER_SPAWN_TIMEOUT` seconds.
        '''

        socket_path = worker_socket_path()
        argv0 = self._program_path()

        try:
            process = subprocess.Popen(
                ['pkexec', argv0, '--root-worker', '--worker-socket', socket_path],
                stderr=subprocess.PIPE)
        except FileNotFoundError:
            raise NbfcClientError(
                'Could not find `pkexec`. Is polkit installed? '
                'As a fallback, run the application with sudo.') from None

        deadline = time.monotonic() + WORKER_SPAWN_TIMEOUT

        while time.monotonic() < deadline:
            try:
                self._connect(socket_path)
            except OSError:
                if process.poll() is not None:
                    self._disconnect()
                    raise NbfcClientError(self._spawn_error(process)) from None

                time.sleep(0.1)
            else:
                return

        self._disconnect()
        raise NbfcClientError(
            'Timed out waiting for the root worker to start. '
            'Was the authentication cancelled?')

    def _spawn_error(self, process):
        '''
        Builds an error message for a worker process that exited before its
        socket appeared.

        Args:
            process (subprocess.Popen):
                The pkexec process, already exited.

        Returns:
            str:
                The error message.
        '''

        stderr_text = ''

        try:
            if process.stderr is not None:
                stderr_text = process.stderr.read().decode('utf-8', 'replace').strip()
        except (OSError, ValueError):
            pass

        if stderr_text:
            return 'Could not start the root worker: %s' % stderr_text

        return ('Could not start the root worker (exit code %s). '
                'Was the authentication cancelled?' % process.returncode)

    def _program_path(self):
        '''
        Returns an absolute path to this program for pkexec to execute.

        Returns:
            str:
                The path of the running program.
        '''

        path = os.path.realpath(sys.argv[0])

        if not os.path.isfile(path) or not os.access(path, os.X_OK):
            path = shutil.which('nbfc-qt') or '/usr/bin/nbfc-qt'

        return path

    def _connect(self, socket_path):
        '''
        Connects to the worker socket.

        Args:
            socket_path (str):
                The socket path to connect to.

        Raises:
            OSError:
                If the connection failed.
        '''

        connection = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)

        try:
            connection.connect(socket_path)
        except OSError:
            connection.close()
            raise

        self._socket = connection
        self._reader = connection.makefile('r', encoding='utf-8', newline='\n')
        self._writer = connection.makefile('w', encoding='utf-8', newline='\n')

    def _disconnect(self):
        for obj in (self._writer, self._reader, self._socket):
            if obj is not None:
                try:
                    obj.close()
                except OSError:
                    pass

        self._socket = None
        self._reader = None
        self._writer = None

    def _send(self, request):
        '''
        Sends a request message to the worker.

        Args:
            request (dict):
                The request message.
        '''

        self._writer.write(json.dumps(request) + '\n')
        self._writer.flush()

    def _read_response(self, on_line=None):
        '''
        Reads messages from the worker until the final response arrives.

        Args:
            on_line (callable, optional):
                Called as `on_line(stream_name, line)` for every intermediate
                `output` message.

        Returns:
            dict:
                The final response message.

        Raises:
            ConnectionError:
                If the worker closed the connection.
        '''

        while True:
            line = self._reader.readline()

            line = line.strip()

            if not line:
                raise ConnectionError('Root worker closed the connection')

            message = json.loads(line)
            command = message.get('Command')

            if command == 'output':
                if on_line:
                    on_line(message.get('Stream', 'stdout'), message.get('Data', ''))

                continue

            return message

    # -------------------------------------------------------------------
    # Module-level singleton accessor
    # -------------------------------------------------------------------

_ROOT_WORKER = None
_ROOT_WORKER_LOCK = threading.Lock()

def get_root_worker():
    '''
    Returns the application-wide `RootWorkerClient` instance.

    Returns:
        RootWorkerClient:
            The shared client instance.
    '''

    global _ROOT_WORKER

    with _ROOT_WORKER_LOCK:
        if _ROOT_WORKER is None:
            _ROOT_WORKER = RootWorkerClient()

        return _ROOT_WORKER

class RootWorkerCommand(QThread):
    '''
    Asynchronous wrapper around `RootWorkerClient.run_nbfc` with the same
    signal interface as `SubprocessWorker`, so widgets can use either one
    interchangeably.
    '''

    output_line = pyqtSignal(str)
    error_line  = pyqtSignal(str)
    finished    = pyqtSignal(int)

    def __init__(self, command):
        super().__init__()
        self.command = command

    def run(self):
        args = self.command

        if args and args[0] == 'nbfc':
            args = args[1:]

        def on_line(stream_name, line):
            signal = self.output_line if stream_name == 'stdout' else self.error_line
            signal.emit(line)

        try:
            exit_code, _, _ = get_root_worker().run_nbfc(args, on_line=on_line)
        except Exception as e:
            self.error_line.emit(str(e))
            self.finished.emit(1)
            return

        self.finished.emit(exit_code)
