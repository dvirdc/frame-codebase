// Portable MB-LBP cascade face detector. See face_detect.h.
//
// Pipeline: integral image -> multi-scale sliding window -> per-window cascade
// evaluation (MB-LBP weak classifiers with 256-bit subset LUTs) -> greedy
// non-maximum suppression (mirrors OpenCV's groupRectangles / minNeighbors).
#include <stddef.h>
#include "face_detect.h"
#include "lbp_cascade.h"

// Static integral image: ii[(height+1)*(width+1)], row stride = width+1.
// ii[r*(W+1)+c] = sum of gray[0..r-1][0..c-1]. int32 holds up to 160*160*255.
static int32_t g_ii[(FD_MAX_DIM + 1) * (FD_MAX_DIM + 1)];

static inline int imin(int a, int b) { return a < b ? a : b; }
static inline int imax(int a, int b) { return a > b ? a : b; }

// Sum of the w x h rectangle whose top-left pixel is (x,y), via the integral
// image with row stride `s` (== image width + 1).
static inline int32_t rectsum(const int32_t *ii, int s, int x, int y, int w, int h)
{
    const int32_t *a = ii + (size_t)y * s + x;
    const int32_t *b = ii + (size_t)(y + h) * s + x;
    return b[w] - b[0] - a[w] + a[0];
}

// Evaluate the full cascade at window origin (wx,wy) with the given block sizes
// for the 3x3 MB-LBP grid. bw/bh are the scaled feature-cell dimensions; the
// feature's (fx,fy) origin is also pre-scaled by the caller via `sc`.
// Returns 1 if the window passes every stage (a face), 0 otherwise.
static int eval_window(const int32_t *ii, int s, int wx, int wy, float sc)
{
    for (int si = 0; si < LBP_NUM_STAGES; si++) {
        const lbp_stage_t *stage = &lbp_stages[si];
        float sum = 0.0f;
        for (int k = 0; k < stage->count; k++) {
            const lbp_stump_t *stump = &lbp_stumps[stage->first + k];
            const lbp_feature_t *f = &lbp_features[stump->feature];

            int bw = (int)(f->w * sc);
            int bh = (int)(f->h * sc);
            if (bw < 1) bw = 1;
            if (bh < 1) bh = 1;
            int ox = wx + (int)(f->x * sc);
            int oy = wy + (int)(f->y * sc);

            // 3x3 grid of bw x bh block sums.
            int32_t c00 = rectsum(ii, s, ox,          oy,          bw, bh);
            int32_t c01 = rectsum(ii, s, ox + bw,     oy,          bw, bh);
            int32_t c02 = rectsum(ii, s, ox + 2 * bw, oy,          bw, bh);
            int32_t c10 = rectsum(ii, s, ox,          oy + bh,     bw, bh);
            int32_t cen = rectsum(ii, s, ox + bw,     oy + bh,     bw, bh);
            int32_t c12 = rectsum(ii, s, ox + 2 * bw, oy + bh,     bw, bh);
            int32_t c20 = rectsum(ii, s, ox,          oy + 2 * bh, bw, bh);
            int32_t c21 = rectsum(ii, s, ox + bw,     oy + 2 * bh, bw, bh);
            int32_t c22 = rectsum(ii, s, ox + 2 * bw, oy + 2 * bh, bw, bh);

            // MB-LBP code: compare the 8 neighbours to the centre, bit order
            // TL,T,TR,R,BR,B,BL,L -> bits 7..0 (OpenCV convention).
            int code = 0;
            code |= (c00 >= cen) << 7;
            code |= (c01 >= cen) << 6;
            code |= (c02 >= cen) << 5;
            code |= (c12 >= cen) << 4;
            code |= (c22 >= cen) << 3;
            code |= (c21 >= cen) << 2;
            code |= (c20 >= cen) << 1;
            code |= (c10 >= cen) << 0;

            // subset is a 256-bit LUT: bit set -> leaf0, clear -> leaf1.
            int bit = (stump->subset[code >> 5] >> (code & 31)) & 1;
            sum += bit ? stump->leaf0 : stump->leaf1;
        }
        if (sum < stage->threshold)
            return 0; // rejected at this stage
    }
    return 1; // survived all stages
}

// --- greedy non-maximum suppression -------------------------------------
// Cluster raw detections that overlap, require >= min_neighbors members, and
// emit each cluster's average rectangle. Mirrors OpenCV groupRectangles.

static int abs_i(int v) { return v < 0 ? -v : v; }

static int overlaps(const face_box_t *a, const face_box_t *b)
{
    // "same group" if each is roughly within the other (eps-style, OpenCV uses
    // 0.2 of the average size as the tolerance).
    int eps_w = (int)(0.2f * (a->w + b->w) * 0.5f + 0.5f);
    int eps_h = (int)(0.2f * (a->h + b->h) * 0.5f + 0.5f);
    return abs_i(a->x - b->x) <= eps_w && abs_i(a->y - b->y) <= eps_h &&
           abs_i(a->w - b->w) <= eps_w && abs_i(a->h - b->h) <= eps_h;
}

static int group_rects(face_box_t *boxes, int n, int min_neighbors,
                       face_box_t *out, int max_faces)
{
    int label[FD_MAX_FACES * 64];
    if (n > (int)(sizeof(label) / sizeof(label[0]))) n = sizeof(label) / sizeof(label[0]);
    for (int i = 0; i < n; i++) label[i] = -1;

    int nclasses = 0;
    for (int i = 0; i < n; i++) {
        if (label[i] != -1) continue;
        label[i] = nclasses;
        for (int j = i + 1; j < n; j++)
            if (label[j] == -1 && overlaps(&boxes[i], &boxes[j]))
                label[j] = nclasses;
        nclasses++;
    }

    int count = 0;
    for (int c = 0; c < nclasses && count < max_faces; c++) {
        int sx = 0, sy = 0, sw = 0, sh = 0, members = 0;
        for (int i = 0; i < n; i++) {
            if (label[i] != c) continue;
            sx += boxes[i].x; sy += boxes[i].y;
            sw += boxes[i].w; sh += boxes[i].h; members++;
        }
        if (members < min_neighbors) continue;
        out[count].x = sx / members;
        out[count].y = sy / members;
        out[count].w = sw / members;
        out[count].h = sh / members;
        count++;
    }
    return count;
}

int face_detect(const uint8_t *gray, int width, int height,
                float scale_step, int step_div, int min_neighbors,
                face_box_t *out, int max_faces)
{
    if (width > FD_MAX_DIM || height > FD_MAX_DIM || width < LBP_WINDOW_W ||
        height < LBP_WINDOW_H)
        return 0;

    const int s = width + 1; // integral row stride
    int32_t *ii = g_ii;

    // Build the integral image (first row & column are zero).
    for (int c = 0; c <= width; c++) ii[c] = 0;
    for (int y = 0; y < height; y++) {
        int32_t row = 0;
        ii[(y + 1) * s] = 0;
        for (int x = 0; x < width; x++) {
            row += gray[(size_t)y * width + x];
            ii[(y + 1) * s + (x + 1)] = ii[y * s + (x + 1)] + row;
        }
    }

    face_box_t raw[FD_MAX_FACES * 64];
    int nraw = 0;
    const int max_raw = (int)(sizeof(raw) / sizeof(raw[0]));

    // Multi-scale: grow the 24x24 window by scale_step each octave.
    for (float sc = 1.0f; ; sc *= scale_step) {
        int win = (int)(LBP_WINDOW_W * sc);
        if (win > imin(width, height)) break;
        int step = imax(1, win / step_div);
        for (int y = 0; y + win <= height; y += step) {
            for (int x = 0; x + win <= width; x += step) {
                if (eval_window(ii, s, x, y, sc)) {
                    if (nraw < max_raw) {
                        raw[nraw].x = x; raw[nraw].y = y;
                        raw[nraw].w = win; raw[nraw].h = win;
                        nraw++;
                    }
                }
            }
        }
    }

    return group_rects(raw, nraw, min_neighbors, out, max_faces);
}
