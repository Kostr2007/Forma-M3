# Проверка нативной Forma в i3/X11

Сборка пакетов из корня репозитория на x86_64-linux

```bash
nix build --no-link --print-out-paths .#forma-workspace-panel .#forma-cursor .#forma-sddm .#forma-lock .#forma-rofi
```

Тема SDDM подхватывает существующие обои и theme.conf.user из /var/lib/m3-sddm. Упаковка блокировщика добавляет патч к i3lock-color. Параметры темы передаёт tools/session/lock-style. Для прикреплённого Rofi нужен FORMA_DOCK_ROFI с бинарником из пакета `.#forma-rofi`, установленная тема launcher и правила композитора из tools/rofi-dock/forma-dock-picom.block. Версия Picom в tests/forma-xrender.conf предназначена для отдельного дисплея.

Тесты запускаются только на изолированном дисплее. Подставьте путь к собранному приложению в переменную APP, путь к версии Rofi с поддержкой Forma в FORMA_DOCK_ROFI. В окружении теста нужны Python с Pillow и NumPy, библиотеки X11, Xvfb, xterm, i3, Picom с XRender, xdotool, xauth, xrdb, xkb-switch, setxkbmap и текущая конфигурация тем этого профиля. Для записи видео нужен ffmpeg. Каждый каталог результата должен быть новым.

```bash
APP="$(nix build --no-link --print-out-paths .#forma-workspace-panel)/bin/forma-workspace-panel"
export FORMA_DOCK_ROFI="$(nix build --no-link --print-out-paths .#forma-rofi)/bin/rofi"
cfg="$PWD/tests/forma-xrender.conf"
python3 tests/forma-m3-routes-x11.py "$APP" /tmp/forma-dark 1440 "$cfg" dark
python3 tests/forma-m3-routes-x11.py "$APP" /tmp/forma-light 1440 "$cfg"
python3 tests/forma-m3-routes-x11.py "$APP" /tmp/forma-compact 365 "$cfg" dark reduced
python3 tests/forma-joins-x11.py "$APP" /tmp/forma-handoff "$cfg"
python3 tests/film-x11.py "$APP" /tmp/forma-layout 1440 "$cfg" dark
```

Флаг --interactive у film-x11.py использует Xephyr. Доступны F5 для поиска, F6 для центра, F7 для календаря и F12 для завершения. Ввод остаётся в окне. Действия питания симулируются. Устройства и каталог Rofi тестовые. Снимок системы не переключается.
