#!/usr/bin/env python3
import sys
import json
import os
import time
from PyQt6.QtWidgets import QApplication, QWidget
from PyQt6.QtCore import (
    Qt,
    QTimer,
    QPointF,
    QFileSystemWatcher,
)
from PyQt6.QtGui import QPainter, QColor, QPolygonF, QPen

CONFIG_FILE = "/home/Yehia/.config/dual-cursor/config.json"


def load_config():
    if not os.path.exists(CONFIG_FILE):
        return {"refresh_rate_hz": 60}
    with open(CONFIG_FILE, "r") as f:
        return json.load(f)


cfg = load_config()
REFRESH_RATE = cfg.get("refresh_rate_hz", 60)
FRAME_TIME_MS = int((1.0 / REFRESH_RATE) * 1000)

LIVE_STATE_FILE = "/dev/shm/dual_cursor_live.json"


class CursorCanvas(QWidget):
    def __init__(self, screen):
        super().__init__()
        self.setWindowFlags(
            Qt.WindowType.FramelessWindowHint
            | Qt.WindowType.WindowStaysOnTopHint
            | Qt.WindowType.WindowTransparentForInput
            | Qt.WindowType.Tool
            | Qt.WindowType.BypassWindowManagerHint
        )
        self.setAttribute(Qt.WidgetAttribute.WA_TranslucentBackground)
        self.setScreen(screen)
        self.setGeometry(screen.geometry())

        self.target_x = -1000
        self.target_y = -1000
        self.inactive_mouse = "sec"
        self.should_draw = True

    def paintEvent(self, event):
        if not getattr(self, "should_draw", True):
            return

        local_x = self.target_x - self.geometry().x()
        local_y = self.target_y - self.geometry().y()

        if local_x < -50 or local_x > self.width() + 50:
            return

        painter = QPainter(self)
        painter.setRenderHint(QPainter.RenderHint.Antialiasing)

        if self.inactive_mouse == "sec":
            fill_color = QColor(0, 0, 0, 90)
            border_color = QColor(255, 105, 180, 200)
        else:
            fill_color = QColor(0, 0, 0, 90)
            border_color = QColor(0, 255, 255, 200)

        painter.setBrush(fill_color)
        pen = QPen(
            border_color,
            1.5,
            Qt.PenStyle.SolidLine,
            Qt.PenCapStyle.RoundCap,
            Qt.PenJoinStyle.RoundJoin,
        )
        painter.setPen(pen)

        poly = QPolygonF(
            [
                QPointF(0.0, 0.0),
                QPointF(0.0, 21.0),
                QPointF(4.5, 17.5),
                QPointF(9.0, 26.0),
                QPointF(12.5, 24.5),
                QPointF(8.5, 15.5),
                QPointF(16.0, 15.5),
            ]
        )

        painter.translate(local_x, local_y)
        painter.drawPolygon(poly)
        painter.end()


class OverlayManager:
    def __init__(self, app):
        self.app = app
        self.windows = []
        self.last_inactive_mouse = None
        self.build_windows()

        # ZERO IDLE CPU FIX: Watch the directory instead of the file to prevent inotify exhaustion
        self.watcher = QFileSystemWatcher()
        self.watcher.addPath("/dev/shm")
        self.watcher.directoryChanged.connect(self.on_dir_changed)

        # Fallback timer just in case the file watcher drops a frame
        self.fallback_timer = QTimer()
        self.fallback_timer.timeout.connect(self.update_pos)
        self.fallback_timer.start(FRAME_TIME_MS * 2)

    def build_windows(self):
        for win in self.windows:
            win.close()
        self.windows.clear()

        self.desktop_geom = self.app.primaryScreen().virtualGeometry()
        for screen in self.app.screens():
            win = CursorCanvas(screen)
            win.show()
            self.windows.append(win)

    def on_dir_changed(self, path):
        self.update_pos()

    def update_pos(self):
        current_geom = self.app.primaryScreen().virtualGeometry()
        if current_geom != self.desktop_geom:
            self.build_windows()
            return

        try:
            if not os.path.exists(LIVE_STATE_FILE):
                return

            with open(LIVE_STATE_FILE, "r") as f:
                data = json.load(f)

            active = data.get("active", "main")
            target_pct_x, target_pct_y = data.get(
                "sec_pos" if active == "main" else "main_pos", [0, 0]
            )
            inactive_mouse = "sec" if active == "main" else "main"

            self.last_inactive_mouse = inactive_mouse

            now = time.time()
            last_activity_main = data.get("last_activity_main", now)
            last_activity_sec = data.get("last_activity_sec", now)
            main_present = data.get("main_present", True)
            sec_present = data.get("sec_present", True)
            inactivity_limit = data.get("inactivity_limit", 300.0)

            should_draw = True
            if inactive_mouse == "sec":
                if not sec_present or (now - last_activity_sec > inactivity_limit):
                    should_draw = False
            else:
                if not main_present or (now - last_activity_main > inactivity_limit):
                    should_draw = False

            global_pixel_x = (
                target_pct_x / 10000.0
            ) * self.desktop_geom.width() + self.desktop_geom.x()
            global_pixel_y = (
                target_pct_y / 10000.0
            ) * self.desktop_geom.height() + self.desktop_geom.y()

            for win in self.windows:
                win.target_x = global_pixel_x
                win.target_y = global_pixel_y
                win.inactive_mouse = inactive_mouse

                local_x = global_pixel_x - win.geometry().x()
                local_y = global_pixel_y - win.geometry().y()
                is_inside = (-50 <= local_x <= win.width() + 50) and (
                    -50 <= local_y <= win.height() + 50
                )

                win.should_draw = should_draw and is_inside

                if win.should_draw:
                    if win.isHidden():
                        win.show()
                    win.update()
                else:
                    if not win.isHidden():
                        win.hide()

        except Exception:
            pass


os.environ["QT_QPA_PLATFORM"] = "xcb"
os.environ["QT_ENABLE_HIGHDPI_SCALING"] = "0"
os.environ["QT_SCALE_FACTOR"] = "1"

if __name__ == "__main__":
    app = QApplication(sys.argv)
    manager = OverlayManager(app)
    sys.exit(app.exec())
