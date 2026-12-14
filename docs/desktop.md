# Forma на рабочем столе

Для знакомства с панелью выполни `nix run .#demo` из корня репозитория в сеансе i3/X11. Отдельная плашка не резервирует верх экрана. Окна и рабочие столы настоящие. Чтобы проверить раскладки без изменений на основном столе, открой два терминала на пустом рабочем столе.

## Верхняя панель

У полной панели есть зависимости от окружения. Нужны запущенный i3, X11, пользовательский systemd с целью `i3-session.target` и свободное место для верхнего дока. Для прозрачных областей и анимаций Rofi используется Picom. Если в этом месте уже работает i3bar, Eww или другая панель, сначала выбери, какой компонент будет резервировать край экрана. Forma откажется занимать его второй раз.

После [подключения модуля Home Manager](NIXOS-NATIVE-PILOT.md#подключение-компонентов) можно собрать такую конфигурацию. Здесь `inputs.forma` — вход flake этого репозитория, переданный в модуль через `extraSpecialArgs`. Для приватного репозитория используй локальный checkout или настроенный доступ к GitHub.

```nix
{ inputs, pkgs, ... }:
let
  forma = inputs.forma;
  packages = forma.packages.${pkgs.stdenv.hostPlatform.system};
in {
  imports = [ forma.homeManagerModules.default ];
  programs.forma-m3.native = {
    package = packages.forma-workspace-panel;
    i3Session = { enable = true; panel = "dock"; };
    components = {
      workspaces.enable = true;
      overview.enable = true;
      layouts.enable = true;
      shelf.enable = true;
      quickSettings.enable = true;
      controls.enable = true;
      calendar.enable = true;
      network.enable = true;
      sound.enable = true;
      notifications.enable = true;
      power.enable = true;
    };
  };
  systemd.user.services.forma-native.Service.Environment = [
    "FORMA_DOCK_ROFI=${packages.forma-rofi}/bin/rofi"
  ];
}
```

Первая проверка после входа — `systemctl --user status forma-native`. При ошибке запуска проверь `journalctl --user -u forma-native -b` и наличие другого дока. Подробности об обычном режиме с плашкой и возврате к предыдущей конфигурации есть в [руководстве по установке](NIXOS-NATIVE-PILOT.md).

### Что зависит от профиля

- Панель получает данные о системе, подключении, плеере и уведомлениях из `m3-eww`, палитру и параметры из `m3-theme` и файлов в `$XDG_CACHE_HOME/m3` (обычно `~/.cache/m3`). Кнопки вызывают команды профиля, включая `m3-toggle`, `m3-lock`, `m3-settings` и `m3-screenshot`. Полный набор служб M3, обои и персональная конфигурация NixOS поставляются отдельно. Без них часть данных и действий будет недоступна.
- Уровни устройств регулирует `wpctl`. Для воспроизведения звуков нужен `pw-play` или `paplay`. Звуки интерфейса включаются в параметрах Forma.
- Действия питания через встроенное подтверждение требуют `allowPowerActions = true`. Внешние команды, например блокировка сеанса или изменение громкости, работают со своей обычной областью доступа и могут менять состояние системы.
- Сборка [Rofi и интеграция с Picom](../tools/rofi-dock/README.md) требуют темы `launcher`. В демо используется собственная полка приложений.

## Привязки i3

Примеры для запущенной службы в режиме `dock`. Выбери свободные комбинации или замени существующие строки в конфигурации i3. При одновременных привязках одной клавиши i3 выдаст ошибку.

```i3
bindsym $mod+space exec --no-startup-id forma-native --show rofiKeyboard
bindsym $mod+c exec --no-startup-id forma-native --show controls
bindsym $mod+n exec --no-startup-id forma-native --show calendar
bindsym $mod+Tab exec --no-startup-id forma-native --show overview
```

В календаре используй колесо мыши или Page Up и Page Down. В центре управления переключай вкладки стрелками. Escape отменяет текущий шаг и возвращает фокус после закрытия.

## Оформление сеанса

Пакеты можно собрать независимо. Эта команда выводит пути в Nix store и оставляет текущий сеанс без изменений.

```bash
nix build --no-link --print-out-paths .#forma-sddm .#forma-lock .#forma-cursor
```

| Пакет | Где его использовать |
| --- | --- |
| `forma-sddm` | Тема `forma` для SDDM Qt 6. Проверь её через `sddm-greeter-qt6 --test-mode --theme "$theme"`, где `theme` указывает на `share/sddm/themes/forma` внутри пакета. Для палитры профиля предусмотрена ссылка на `/var/lib/m3-sddm/theme.conf.user`. |
| `forma-lock` | i3lock-color с патчем отрисовки. Для включения оформления служба блокировки запускает i3lock с `M3_LOCK_SCREEN=1`. Пример аргументов находится в [lock-style](../tools/session/lock-style). Перед заменой проверь вход и возврат в сеанс в отдельной виртуальной машине. |
| `forma-cursor` | Тема Xcursor с именем `Forma`. В Home Manager задай её в `home.pointerCursor.name`, а сам пакет — в `home.pointerCursor.package`. Для дополнительных форм указателя оставь установленной тему `phinger-cursors-dark`. |

## Проверка выпуска

Проверены сборка для x86_64-linux, запуск панели i3/X11, возврат фокуса, календарь и управление клавиатурой. В изолированной сессии проверены смена вкладок, перехват движения при смене меню, компактная ширина, сокращённое движение, запуск тестового приложения через Rofi и звук. [Сценарии воспроизведения](expressive-candidate.md).

Для SDDM использован тестовый режим. Для блокировки проверены внешний вид, ввод и удаление символов. Подтверждение питания в тестах имитировалось. Полный цикл входа с паролем, все сочетания состояний и масштабов и независимый визуальный обзор остаются за пределами этой проверки. Виртуальный GLX на Xvfb пропускал обновление кадра календаря. На рабочем X11 с Picom GLX и в изолированном XRender смена месяца подтверждена.

При отдельных повторных открытиях календаря в рабочем сеансе сработал обработчик Escape ещё до завершения анимации. Источник события не установлен. В тестовом сеансе i3 проблема не воспроизвелась.
