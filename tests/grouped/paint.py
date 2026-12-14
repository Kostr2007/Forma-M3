"""Paint only. No display, session, keyboard, authentication or locker process."""

from pathlib import Path
import subprocess, sys, re

src = Path(sys.argv[1])
dest = Path(sys.argv[2]).resolve()
dest.mkdir(exist_ok=True, parents=True)
p = "\n".join(x[1:] for x in src.read_text().splitlines() if x.startswith("+"))


def section(a, b):
    return p[p.index(a) : p.index(b, p.index(a))]


colors = dict(
    re.findall(
        r"--(\w+)-color=([0-9a-f]{8})", Path("tools/session/lock-style").read_text()
    )
)
c = """
#include <cairo.h>
#include <math.h>
#include <stddef.h>
#include <stdbool.h>
typedef struct { double red,green,blue,alpha; } rgba_t;
typedef struct { const char *str; rgba_t color; cairo_font_face_t *font; bool show; } text_t;
typedef struct { double screen_x, screen_y; text_t date_text,time_text,greeter_text,status_text,keylayout_text; } DrawData;
enum { STATE_AUTH_IDLE,STATE_AUTH_VERIFY,STATE_AUTH_WRONG,STATE_AUTH_LOCK,STATE_I3LOCK_LOCK_FAILED,STATE_BACKSPACE_ACTIVE,STATE_NOTHING_TO_DELETE,STATE_KEY_ACTIVE };
static int auth_state,unlock_state,input_position;
static bool unlock_indicator=true;
#define show_caps_lock_indicator() false
#define get_font_face(x) NULL
static rgba_t background={.106,.094,.122,1};
"""
for k, v in colors.items():
    c += (
        "static rgba_t "
        + k
        + "16={"
        + ",".join(str(x / 255) for x in bytes.fromhex(v))
        + "};\n"
    )
c += section("typedef struct {\n    bool enabled;", "extern struct ev_loop")
c += section("static double material_decelerate", "static MaterialFrame material_frame")
c += section("static void material_source", "static void draw_elements")
c += """
int main(void) {
    cairo_surface_t *s=cairo_image_surface_create(CAIRO_FORMAT_RGB24,2280,790);
    cairo_t *ctx=cairo_create(s);
    material_source(ctx,background); cairo_paint(ctx);
    cairo_select_font_face(ctx,"DejaVu Sans",0,0);
    cairo_font_face_t *f=cairo_get_font_face(ctx);
    MaterialFrame frame={true,false,1,1,1};
    for (int i=0;i<3;i++) {
        auth_state=i;
        DrawData d={760*i,0,{"Суббота, 12 декабря",date16,f,true},{"14:25",time16,f,true},
        {"Сеанс заблокирован",greeter16,f,true},
        {i==1?"Проверяем…":"Неверный пароль. Повторите попытку.",i==1?verif16:wrong16,f,true},{"RU",layout16,f,true}};
        draw_material_lock(ctx,&d,760,790,&frame);
    }
    return cairo_surface_write_to_png(s,"drawing.png");
}
"""
(dest / "paint.c").write_text(c)
subprocess.run(
    ["cc", "paint.c", *sys.argv[3:], "-lm", "-o", "paint"], cwd=dest, check=True
)
subprocess.run(["./paint"], cwd=dest, check=True)
