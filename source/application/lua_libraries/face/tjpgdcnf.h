/*----------------------------------------------*/
/* TJpgDec System Configurations R0.03          */
/* Configured for the Frame face detector:      */
/*  - grayscale (luma-only) output               */
/*  - 1/1..1/8 descaling enabled                 */
/*  - 32-bit fast decode (Cortex-M4)             */
/*----------------------------------------------*/

#define JD_SZBUF        512
/* Specifies size of stream input buffer */

#define JD_FORMAT       0
/* Output pixel format. 0:RGB888  1:RGB565  2:Grayscale(8-bit)
   NOTE: this LVGL copy of TJpgDec has a broken grayscale (==2) path -- it never
   fills workbuf with Y -- so we output RGB888 and compute luma in the output
   callback instead. The RGB path is the one LVGL maintains, so it's reliable. */

#define JD_USE_SCALE    1
/* Output descaling: 0:Disable 1:Enable (capture larger, decode down to 128) */

#define JD_TBLCLIP      1
/* Table-based saturation arithmetic (faster, +~1KB code). */

#define JD_FASTDECODE   1
/* 0:8/16-bit  1:+32-bit barrel shifter (M4)  2:+huffman LUT (more RAM) */
