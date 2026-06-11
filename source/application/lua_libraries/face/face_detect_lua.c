/*
 * On-device face detection for Frame.
 *
 * Exposes frame.detect_faces(jpeg [, min_neighbors]) to Lua:
 *   - jpeg: a complete JPEG image (the Lua app assembles it from
 *           frame.camera.read(), which already prepends the correct header).
 *   - returns an array of { x=, y=, w=, h= } face boxes in the JPEG's own pixel
 *     coordinates (the captured resolution; capture at <=128 so it fits the
 *     detector's working buffers).
 *
 * The decode (TJpgDec, RGB888 -> luma) and the MB-LBP cascade (face_detect.c)
 * were validated bit-for-bit against OpenCV on the host before landing here.
 */

#include <stdint.h>
#include <stddef.h>

#include "lua.h"
#include "lauxlib.h"

#include "face_detect.h"
#include "tjpgd.h"

// --- decode working memory (static; see the RAM budget in the project notes) -
// gray output buffer (luma) and the TJpgDec work pool. The integral image lives
// statically inside face_detect.c. The JPEG input stays in the Lua string.
static uint8_t fd_gray[FD_MAX_DIM * FD_MAX_DIM];
static uint8_t fd_pool[8192];

// TJpgDec input: a complete JPEG held in memory (the Lua string).
typedef struct {
    const uint8_t *data;
    size_t size;
    size_t pos;
} jpeg_src_t;

static size_t fd_in(JDEC *jd, uint8_t *buf, size_t len)
{
    jpeg_src_t *s = (jpeg_src_t *)jd->device;
    size_t avail = s->size - s->pos;
    if (len > avail) len = avail;
    if (buf) memcpy(buf, s->data + s->pos, len); // buf==NULL -> skip
    s->pos += len;
    return len;
}

// TJpgDec output: RGB888 (B,G,R order in workbuf) -> BT.601 luma into fd_gray,
// box-averaging by fd_ratio so we can capture sharp at e.g. 256 and detect at
// 128. (This LVGL build of TJpgDec has a broken grayscale path AND a broken
// descaler, so we output RGB at 1/1 and do both luma + downscale here.)
static int fd_out_w, fd_out_h;   // detection (downscaled) dimensions
static int fd_ratio = 1;         // decode -> detection box-downscale factor

static int fd_out(JDEC *jd, void *bitmap, JRECT *rect)
{
    (void)jd;
    const uint8_t *src = (const uint8_t *)bitmap;
    const int R = fd_ratio;
    const int rect_w = rect->right - rect->left + 1;
    const int ox0 = rect->left / R, oy0 = rect->top / R;
    const int ocols = rect_w / R;
    const int orows = (rect->bottom - rect->top + 1) / R;

    for (int oy = 0; oy < orows; oy++) {
        for (int ox = 0; ox < ocols; ox++) {
            int sum = 0;
            for (int dy = 0; dy < R; dy++) {
                const uint8_t *p = src + (((oy * R + dy) * rect_w + ox * R) * 3);
                for (int dx = 0; dx < R; dx++) {
                    sum += (77 * p[2] + 150 * p[1] + 29 * p[0]) >> 8; // B,G,R order
                    p += 3;
                }
            }
            int gx = ox0 + ox, gy = oy0 + oy;
            // The Frame camera is mounted rotated 90 deg, so faces arrive
            // sideways and the (frontal) cascade can't read them. Store the
            // pixel at its 90-deg-counter-clockwise position so face_detect
            // sees an upright image. (detection image is square: fd_out_w==fd_out_h)
            if (gx < fd_out_w && gy < fd_out_h)
                fd_gray[(fd_out_w - 1 - gx) * fd_out_w + gy] = (uint8_t)(sum / (R * R));
        }
    }
    return 1;
}

static int lua_detect_faces(lua_State *L)
{
    size_t jpeg_len = 0;
    const uint8_t *jpeg = (const uint8_t *)luaL_checklstring(L, 1, &jpeg_len);
    int min_neighbors = (int)luaL_optinteger(L, 2, 4);

    JDEC jd;
    jpeg_src_t src = { jpeg, jpeg_len, 0 };
    JRESULT rc = jd_prepare(&jd, fd_in, fd_pool, sizeof(fd_pool), &src);
    if (rc != JDR_OK)
        luaL_error(L, "jpeg decode prepare failed (%d)", (int)rc);

    // Decode at 1/1 (TJpgDec's hardware descaler corrupts detection), then
    // box-downscale to <= FD_MAX_DIM in fd_out. Lets us capture sharp at 256
    // and detect at 128. fd_ratio is chosen so capture/ratio fits the detector.
    fd_ratio = (jd.width + FD_MAX_DIM - 1) / FD_MAX_DIM; // ceil(width / FD_MAX_DIM)
    if (fd_ratio < 1) fd_ratio = 1;
    fd_out_w = jd.width / fd_ratio;
    fd_out_h = jd.height / fd_ratio;
    if (fd_out_w > FD_MAX_DIM || fd_out_h > FD_MAX_DIM)
        luaL_error(L, "capture %dx%d does not reduce to <=%d (use a multiple of %d)",
                   (int)jd.width, (int)jd.height, FD_MAX_DIM, FD_MAX_DIM);

    rc = jd_decomp(&jd, fd_out, 0);
    if (rc != JDR_OK)
        luaL_error(L, "jpeg decode failed (%d)", (int)rc);

    face_box_t boxes[FD_MAX_FACES];
    int n = face_detect(fd_gray, fd_out_w, fd_out_h,
                        1.2f, 12, min_neighbors, boxes, FD_MAX_FACES);

    // Return an array of { x, y, w, h } tables (1-based, in capture pixels).
    lua_createtable(L, n, 0);
    for (int i = 0; i < n; i++) {
        lua_createtable(L, 0, 4);
        lua_pushinteger(L, boxes[i].x); lua_setfield(L, -2, "x");
        lua_pushinteger(L, boxes[i].y); lua_setfield(L, -2, "y");
        lua_pushinteger(L, boxes[i].w); lua_setfield(L, -2, "w");
        lua_pushinteger(L, boxes[i].h); lua_setfield(L, -2, "h");
        lua_rawseti(L, -2, i + 1);
    }
    return 1;
}

void lua_open_face_library(lua_State *L)
{
    lua_getglobal(L, "frame");

    lua_pushcfunction(L, lua_detect_faces);
    lua_setfield(L, -2, "detect_faces");

    lua_pop(L, 1);
}
