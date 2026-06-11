// Portable MB-LBP cascade face detector. No platform deps (stdint only), no
// dynamic allocation, no floating-point beyond the cascade's leaf/threshold
// adds (the nRF52840 has a hardware FPU). Same code runs on the host (for
// validation) and in the Frame firmware.
#ifndef FACE_DETECT_H
#define FACE_DETECT_H

#include <stdint.h>

// Largest grayscale image the detector will accept. Sets the static integral-
// image footprint: (FD_MAX_DIM+1)^2 * 4 bytes. 160 -> ~103 KB. Shrink for the
// firmware if RAM is tight (and re-validate on host at the same size).
#ifndef FD_MAX_DIM
#define FD_MAX_DIM 160
#endif

#define FD_MAX_FACES 16

typedef struct {
    int x, y, w, h;
} face_box_t;

// Detect frontal faces in a grayscale image (row-major, 1 byte/pixel,
// stride == width). width,height must each be <= FD_MAX_DIM.
//
// step_div   : sliding-window step = max(1, window/step_div). Larger = faster,
//              coarser. ~12 is a good default.
// scale_step : window growth per octave, e.g. 1.2f. Larger = faster, coarser.
// min_neighbors : minimum overlapping raw hits to keep a face (noise reject).
//
// Writes up to FD_MAX_FACES boxes into out[]; returns the count.
int face_detect(const uint8_t *gray, int width, int height,
                float scale_step, int step_div, int min_neighbors,
                face_box_t *out, int max_faces);

#endif // FACE_DETECT_H
