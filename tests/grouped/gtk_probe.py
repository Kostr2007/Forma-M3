"""GTK3 probe via public GTK/GDK functions, no desktop settings daemon."""

import ctypes as C
import os
from pathlib import Path

lib = os.environ.get("GTK3_LIB", "libgtk-3.so.0")
gtk = C.CDLL(lib)
gdk = C.CDLL(str(Path(lib).with_name("libgdk-3.so.0")))
P, I, S = C.c_void_p, C.c_int, C.c_char_p


def fn(name, result, *args):
    f = getattr(gdk if name.startswith("gdk_") else gtk, name)
    f.restype = result
    f.argtypes = args
    return f


fn("gtk_init", None, P, P)(None, None)
win = fn("gtk_window_new", P, I)(0)
fn("gtk_window_set_title", None, P, S)(win, b"FormaGtkProbe")
grid = fn("gtk_fixed_new", P)()
add = fn("gtk_container_add", None, P, P)
add(win, grid)
provider = fn("gtk_css_provider_new", P)()
fn("gtk_css_provider_load_from_data", I, P, S, C.c_long, P)(
    provider,
    b"#pale { background-color:#faf7f2; color:#242329; } #ink { background-color:#242329; color:#faf7f2; } label {font-size:16px;}",
    -1,
    None,
)
fn("gtk_style_context_add_provider_for_screen", None, P, P, I)(
    fn("gdk_screen_get_default", P)(), provider, 600
)
items = []
for i, text in enumerate(["Выбор", "Ссылка", "Текст", "Размер", "Пауза"] * 2):
    box = fn("gtk_event_box_new", P)()
    fn("gtk_widget_set_name", None, P, S)(box, b"pale" if i < 5 else b"ink")
    fn("gtk_widget_set_size_request", None, P, I, I)(box, 160, 100)
    fn("gtk_fixed_put", None, P, P, I, I)(grid, box, 160 * (i % 5), 100 * (i // 5))
    label = fn("gtk_label_new", P, S)(text.encode())
    fn("gtk_label_set_xalign", None, P, C.c_float)(label, 0.13)
    add(box, label)
    items.append(box)
fn("gtk_widget_show_all", None, P)(win)
for i, box in enumerate(items):
    name = [b"default", b"pointer", b"text", b"ew-resize", b"wait"][i % 5]
    cursor = fn("gdk_cursor_new_from_name", P, P, S)(
        fn("gdk_display_get_default", P)(), name
    )
    assert cursor
    fn("gdk_window_set_cursor", None, P, P)(
        fn("gtk_widget_get_window", P, P)(box), cursor
    )
fn("gtk_main", None)()
