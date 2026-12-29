#!/usr/bin/env python3

import sys
import base64
import signal
import argparse

# =============================================================================
# Make Qt6 compatible with Qt5
# =============================================================================

def make_qt5_compatible():
    setattr(Qt,              'AlignCenter', Qt.AlignmentFlag.AlignCenter)
    setattr(Qt,              'Popup',       Qt.WindowType.Popup)
    setattr(Qt,              'Vertical',    Qt.Orientation.Vertical)
    setattr(Qt,              'Checked',     Qt.CheckState.Checked)
    setattr(QSystemTrayIcon, 'Trigger',     QSystemTrayIcon.ActivationReason.Trigger)
    setattr(QSystemTrayIcon, 'Context',     QSystemTrayIcon.ActivationReason.Context)

# =============================================================================
# NBFC-Qt-Tray Command Line Options
# =============================================================================

#include common/qt_help.py

argp = argparse.ArgumentParser(
    prog='nbfc-qt-tray',
    description='Qt-based tray app for NBFC-Linux',
    epilog=QT_HELP_TEXT,
    formatter_class=argparse.RawDescriptionHelpFormatter)

argp.add_argument('--version', action='version', version='%(prog)s 1.3.0')

#ifeq QT_VERSION 0
grp = argp.add_argument_group(title='Qt version')

grp.add_argument('--qt5',
    help='Use PyQt5',
    dest='qt_version', action='store_const', const=5)

grp.add_argument('--qt6',
    help='Use PyQt6',
    dest='qt_version', action='store_const', const=6)
#endif

opts, qt_args = argp.parse_known_args()

# =============================================================================
# Import Qt5/Qt6
# =============================================================================

#ifeq QT_VERSION 0
if opts.qt_version is None:
    try:
        from PyQt6.QtWidgets import *
        from PyQt6.QtCore import Qt, QPoint
        from PyQt6.QtGui import QIcon, QCursor, QPixmap
        make_qt5_compatible()
    except ImportError:
        try:
            from PyQt5.QtWidgets import *
            from PyQt5.QtCore import Qt, QPoint
            from PyQt5.QtGui import QIcon, QCursor, QPixmap
        except ImportError:
            print("Please install Python Qt bindings (PyQt5 or PyQt6)")
            sys.exit(1)

elif opts.qt_version == 5:
    from PyQt5.QtWidgets import *
    from PyQt5.QtCore import Qt, QPoint
    from PyQt5.QtGui import QIcon, QCursor, QPixmap

elif opts.qt_version == 6:
    from PyQt6.QtWidgets import *
    from PyQt6.QtCore import Qt, QPoint
    from PyQt6.QtGui import QIcon, QCursor, QPixmap
    make_qt5_compatible()
#endif

#ifeq QT_VERSION 5
from PyQt5.QtWidgets import *
from PyQt5.QtCore import Qt, QPoint
from PyQt5.QtGui import QIcon, QCursor, QPixmap
#endif

#ifeq QT_VERSION 6
from PyQt6.QtWidgets import *
from PyQt6.QtCore import Qt, QPoint
from PyQt6.QtGui import QIcon, QCursor, QPixmap
make_qt5_compatible()
#endif

#include common/nbfc_client.py
#include ico.py

NBFC_CLIENT = NbfcClient()

def get_icon():
    data = base64.b64decode(ICON_BASE64)
    pix = QPixmap()
    pix.loadFromData(data)
    return QIcon(pix)

class FanWidget(QWidget):
    def __init__(self, index, fan_info):
        super().__init__()
        self.index = index
        layout = QVBoxLayout(self)
        layout.setContentsMargins(5, 5, 5, 5)
        layout.setSpacing(4)

        # Name label
        lbl = QLabel(('#%d %s' % (index, fan_info["Name"]))[:20])
        lbl.setAlignment(Qt.AlignCenter)
        layout.addWidget(lbl)

        # Current speed and temperature
        info = QLabel(f'{fan_info["CurrentSpeed"]:.0f}%  {fan_info["Temperature"]:.0f}°C')
        info.setAlignment(Qt.AlignCenter)
        layout.addWidget(info)

        # Vertical slider (0-100)
        self.slider = QSlider(Qt.Vertical)
        self.slider.setRange(0, 100)
        self.slider.setSingleStep(1)
        initial = fan_info["RequestedSpeed"]
        self.slider.setValue(max(0, min(100, round(initial))))
        self.slider.valueChanged.connect(self._on_slider_change)
        layout.addWidget(self.slider, stretch=1)

        # Auto checkbox
        self.checkbox = QCheckBox("Auto")
        self.checkbox.setChecked(fan_info["AutoMode"])
        self.checkbox.stateChanged.connect(self._on_auto_toggle)
        layout.addWidget(self.checkbox)

    def _on_slider_change(self, val):
        # Volume-control logic (tray spec): dragging the slider while auto is
        # on turns auto off and sends the value manually. The checkbox signal
        # is blocked for the programmatic toggle so the drag is the only
        # request.
        if self.checkbox.isChecked():
            self.checkbox.blockSignals(True)
            self.checkbox.setChecked(False)
            self.checkbox.blockSignals(False)
        try:
            # Fire and forget (check=False): this handler runs on every slider
            # drag event, so skipping the daemon's response is faster. Daemon-
            # side errors then go unreported.
            NBFC_CLIENT.set_fan_speed(val, self.index, check=False)
        except Exception as e:
            print('Error:', e, file=sys.stderr)

    def _on_auto_toggle(self, state):
        auto = self.checkbox.isChecked()
        try:
            # Fire and forget (check=False), like the slider handler above.
            NBFC_CLIENT.set_fan_speed("auto" if auto else self.slider.value(), self.index, check=False)
        except Exception as e:
            print('Error:', e, file=sys.stderr)


class FanControlWidget(QWidget):
    def __init__(self):
        if QApplication.platformName() == 'xcb':
            # X11: Popup -> override-redirect, the WM does not manage the
            # window, so move() in show_at_cursor() positions it exactly
            flags = Qt.WindowType.Popup
        else:
            # Wayland: no client-side positioning (xdg-shell has no position
            # protocol), the compositor decides where the window appears
            flags = Qt.WindowType.Window | Qt.WindowType.FramelessWindowHint | Qt.WindowType.WindowStaysOnTopHint
        super().__init__(None, flags=flags)
        outer_layout = QVBoxLayout(self)
        outer_layout.setContentsMargins(5, 5, 5, 5)
        outer_layout.setSpacing(4)
        self.notice_label = QLabel('')
        self.notice_label.setAlignment(Qt.AlignCenter)
        self.notice_label.setVisible(False)
        outer_layout.addWidget(self.notice_label)
        self.layout = QHBoxLayout()
        self.layout.setSpacing(10)
        outer_layout.addLayout(self.layout)
        self.fan_widgets = []

    def focusOutEvent(self, event):
        self.hide()

    def load(self):
        # Attempt to retrieve status
        try:
            status = NBFC_CLIENT.get_status()
        except Exception:
            status = None

        # Clear old widgets
        for widget in self.fan_widgets:
            self.layout.removeWidget(widget)
            widget.deleteLater()
        self.fan_widgets.clear()

        if status is None:
            # Daemon not running (tray spec): the popup shows a fixed notice;
            # the tray icon stays normal.
            self.notice_label.setText('NBFC-Linux not running')
            self.notice_label.setVisible(True)
            self.adjustSize()
            return

        # Read-only service (tray spec): show the notice; the controls stay
        # active as usual.
        self.notice_label.setText('Service is read-only')
        self.notice_label.setVisible(bool(status.get('ReadOnly', False)))

        # Create new FanWidgets
        for idx, fan_info in enumerate(status.get("Fans", [])):
            widget = FanWidget(idx, fan_info)
            self.layout.addWidget(widget)
            self.fan_widgets.append(widget)

        self.adjustSize()

    def show_at_cursor(self):
        self.load()
        cursor = QCursor.pos()
        screen = QApplication.screenAt(cursor) or QApplication.primaryScreen()
        screen = screen.availableGeometry()
        w, h = self.width(), self.height()
        x = cursor.x() - w // 2
        y = cursor.y() - h - 10
        # clamp to screen bounds
        x = max(screen.left(), min(x, screen.right() - w))
        y = max(screen.top(), min(y, screen.bottom() - h))
        self.move(x, y)
        self.show()
        self.activateWindow()
        self.raise_()


class TrayApp:
    def __init__(self):
        self.app = QApplication([sys.argv[0]] + qt_args)
        self.app.setQuitOnLastWindowClosed(False)
        self.ctrl = FanControlWidget()

        # Tray icon
        self.tray = QSystemTrayIcon(get_icon(), self.app)

        # Left-click toggles popup; right-click shows the same popup (tray
        # spec: no context menu, no quit entry)
        self.tray.activated.connect(self.on_tray_activated)
        self.tray.show()

    def on_tray_activated(self, reason):
        if reason in (QSystemTrayIcon.Trigger, QSystemTrayIcon.Context):  # left / right click
            if self.ctrl.isVisible():
                self.ctrl.hide()
            else:
                self.ctrl.show_at_cursor()

    def run(self):
        sys.exit(self.app.exec())

if __name__ == "__main__":
    # Make Ctrl+C work
    signal.signal(signal.SIGINT, signal.SIG_DFL)

    TrayApp().run()
