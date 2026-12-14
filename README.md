<p align="center">
  <img src="docs/media/forma.svg" width="100%" alt="Forma M3">
</p>

<p align="center">
  <strong>Material You для NixOS и i3</strong><br>
  Панель, поиск, экран входа и блокировка в цветах твоих обоев.
</p>

<p align="center">
  <a href="https://github.com/Kostr2007/Forma-M3/releases/download/v0.2.0/Forma.mp4"><picture><source media="(max-width: 530px)" srcset="docs/media/play.svg"><img src="docs/media/watch.svg" alt="Смотреть со звуком, 29 секунд"></picture></a>
  <a href="docs/NIXOS-NATIVE-PILOT.md"><img src="docs/media/install.svg" width="127" alt="Установка в NixOS"></a>
  <a href="https://github.com/Kostr2007/Forma-M3/releases/tag/v0.2.0"><img src="docs/media/release.svg" width="99" alt="Релиз v0.2.0"></a>
</p>

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/media/desktop.jpg">
  <img src="docs/media/desktop.gif" width="100%" alt="Календарь вырастает из часов. При выборе звука календарь сворачивается, а регулятор открывается под значком динамика.">
</picture>

## От часов до громкости

Нажми на часы, пролистай месяц и сразу выбери звук. Календарь свернётся к часам, а под значком динамика появится регулятор. Можно передумать на полпути. <kbd>Esc</kbd> вернёт фокус в окно, где ты работал.

**Рабочие столы** помнят, из какого окна ты пришёл. **Центр управления** разделяет громкость системы и звуки самой Forma. **Rofi** открывается прямо под кнопкой панели или отдельным окном по горячей клавише.

<p align="center">
  <img src="docs/media/entry.jpg" width="49%" alt="Экран входа SDDM с часами в форме цветка и полем пароля">
  <img src="docs/media/launcher.jpg" width="49%" alt="Поиск Rofi с клавиатурным фокусом и сеткой приложений">
</p>

## Попробовать в i3

Нужны X11, запущенный i3 и Nix с поддержкой flakes. В корне репозитория запусти отдельную панель с кнопками.

```bash
nix run .#demo
```

Выбери «Столы» или «Обзор». Переключение окон работает в текущем сеансе. Для выхода нажми <kbd>Ctrl</kbd> + <kbd>C</kbd> в терминале. Команда сохраняет штатную панель и тему входа. Действия питания в этом запуске имитируются.

## Собрать свой рабочий стол

| Что подключить | С чего начать |
| --- | --- |
| Панель Qt Quick и горячие клавиши | [NixOS и Home Manager](docs/NIXOS-NATIVE-PILOT.md) · [Привязки i3](docs/desktop.md) |
| Поиск приложений | [Rofi Material You и правила Picom](tools/rofi-dock/README.md) |
| Вход, блокировка и курсор | [SDDM, i3lock-color и Xcursor](docs/desktop.md#оформление-сеанса) |
| Звуки | [20 сигналов и их синтез](docs/WORKSPACE-SOUND.md) · [Скачать WAV](https://github.com/Kostr2007/Forma-M3/releases/download/v0.2.0/Forma-sounds.zip) |

В записи показана полная конфигурация с Picom, темой Rofi и службами M3. Данные приложений и устройств тестовые. [Какие компоненты нужны и что проверено](docs/desktop.md)

<details>
<summary><strong>Дизайн, прототипы и разработка</strong></summary>

- [Визуальный контракт](docs/DESIGN.md) и [ориентиры Material 3 Expressive](docs/design-references.md)
- [Устройство нативных переходов](docs/native-m3-routes.md) и [проверка в X11](docs/expressive-candidate.md)
- [HTML-лаборатория](prototype/index.html), [первый запуск](docs/NIXOS.md) и [макет рабочих столов](docs/DESKTOP-WORKSPACE.md)
- [Пуск](docs/LAUNCHER.md), [план нативной версии](docs/NATIVE-PLAN.md) и [история проекта](ROADMAP.md)

</details>

---

<sub>Forma M3 — независимый проект для Linux. В основе дизайна лежит <a href="https://m3.material.io/">Material 3</a> от Google.</sub>
