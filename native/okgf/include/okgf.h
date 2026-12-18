#ifndef OKGF_RECOVERED_H
#define OKGF_RECOVERED_H
#include <stdint.h>
#ifdef _WIN32
#define SR_IMAGE_API __declspec(dllexport)
#else
#define SR_IMAGE_API __attribute__((visibility("default")))
#endif
#if defined(_MSC_VER)
#define OKGF_CALL __cdecl
#elif defined(__i386__)
#define OKGF_CALL __attribute__((cdecl))
#else
#define OKGF_CALL
#endif
#ifdef __cplusplus
extern "C" {
#endif

typedef struct OkgfRect {
    int32_t left, top, right, bottom;
} OkgfRect;
#define OKGF_RECT_ARGS                                                                             \
    void *dest, int32_t dest_pitch, int32_t dest_x, int32_t dest_y, const void *source,            \
        int32_t source_pitch, int32_t source_x, int32_t source_y, int32_t width, int32_t height

SR_IMAGE_API void OKGF_CALL OKGR_AlphaSimpleBuf_Draw_16(OKGF_RECT_ARGS);
SR_IMAGE_API void OKGF_CALL OKGF_ConvertRGBto565(const void *src, void *dest, int32_t pitch,
                                                 int32_t w, int32_t h);
SR_IMAGE_API void OKGF_CALL OKGF_Convert565toBGRA(const void *src, int32_t sp, void *dest,
                                                  int32_t dp, int32_t w, int32_t h);
SR_IMAGE_API int32_t OKGF_CALL rescale_lanczos(void *dest, int32_t width, int32_t height,
                                               int32_t pitch, const void *src, int32_t sw,
                                               int32_t sh, int32_t sp, int32_t bpp);
SR_IMAGE_API int32_t OKGF_CALL sr_inflate(void *dest, int32_t expected, const void *source,
                                          int32_t size);

/* Line clip rectangles have exclusive right/bottom boundaries. Rejected clips
 * leave endpoint/color outputs untouched; accepted clips may swap endpoints. */
SR_IMAGE_API int32_t OKGF_CALL OKGR_Line_Clip(int32_t *x1, int32_t *y1, int32_t *x2, int32_t *y2,
                                              const OkgfRect *clip);
SR_IMAGE_API int32_t OKGF_CALL OKGR_LineColor_Clip(int32_t *x1, int32_t *y1, uint32_t *color1,
                                                   int32_t *x2, int32_t *y2, uint32_t *color2,
                                                   const OkgfRect *clip);
SR_IMAGE_API void OKGF_CALL OKGR_PixelAlpha_16(void *pixel, uint16_t color, uint8_t alpha);
/* Trapezium clip right and bottom are exclusive. */
#define OKGF_TRAPEZIUM_ARGS                                                                        \
    void *pixels, int32_t pitch, int32_t top_left, int32_t top_right, int32_t top_y,               \
        int32_t bottom_left, int32_t bottom_right, int32_t bottom_y
SR_IMAGE_API void
    OKGF_CALL OKGR_FillTrapezium_DWORD(OKGF_TRAPEZIUM_ARGS, uint32_t color, const OkgfRect *clip);

/* GI layers use the ordinal values of TGiLayer in GR_Native. Clips are inclusive. */
SR_IMAGE_API int32_t OKGF_CALL decode_gi_layer(void *dest, int32_t pitch, const void *source,
                                               int32_t size, int32_t width, int32_t height,
                                               int32_t layer);
SR_IMAGE_API int32_t OKGF_CALL draw_gi_layer_565(void *dest, int32_t pitch, int32_t x, int32_t y,
                                                 const void *source, int32_t size, int32_t layer,
                                                 const OkgfRect *clip);
SR_IMAGE_API int32_t OKGF_CALL apply_frame_delta(void *dest, int32_t pitch, const void *source,
                                                 int32_t size, int32_t width, int32_t height,
                                                 int32_t format);
SR_IMAGE_API void OKGF_CALL OKGR_MaskBuf_DrawClip_DWORD(void *dest, int32_t pitch, int32_t x,
                                                        int32_t y, const void *source,
                                                        uint32_t color, const OkgfRect *clip);
SR_IMAGE_API void OKGF_CALL OKGR_TransBuf_FillAlphaClip_RGBA(void *dest, int32_t pitch, int32_t x,
                                                             int32_t y, const void *source,
                                                             const OkgfRect *clip, uint32_t color);

/* Image pitches are measured in bytes. Pixel and stream storage is little-endian. */
typedef enum OkgfImageKind {
    OKGF_IMAGE_UNKNOWN = 0,
    OKGF_IMAGE_BMP = 1,
    OKGF_IMAGE_INDEXED_BMP = 2,
    OKGF_IMAGE_JPEG = 3,
    OKGF_IMAGE_PNG = 4,
    OKGF_IMAGE_INDEXED_PSD = 5,
    OKGF_IMAGE_GRAYSCALE_PSD = 6,
    OKGF_IMAGE_RGB_PSD = 7,
    OKGF_IMAGE_CMYK_PSD = 8
} OkgfImageKind;

/* Codec readers borrow the source bytes until they are decoded or cancelled. */
typedef struct OkgfBmpReadContext {
    const uint8_t *header;
    const uint8_t *pixels;
    int32_t palette_count;
    const uint8_t *source_data;
    int32_t source_size;
} OkgfBmpReadContext;
OkgfBmpReadContext *OKGF_CALL OKGR_ReadStart_BMP_Buf(const uint8_t *source, int32_t source_size,
                                                     int32_t *width, int32_t *height);
OkgfBmpReadContext *OKGF_CALL OKGR_ReadStart_BMPPAL_Buf(const uint8_t *source, int32_t source_size,
                                                        int32_t *width, int32_t *height,
                                                        int32_t *palette_count);
int32_t OKGF_CALL OKGF_Read_BMP(OkgfBmpReadContext *context, void *pixels, int32_t pitch_bytes);
int32_t OKGF_CALL OKGF_Read_BMPPAL(OkgfBmpReadContext *context, void *pixels, int32_t pitch_bytes,
                                   void *palette_rgb);
void OKGF_CALL okgf_cancel_read_bmp(OkgfBmpReadContext *context);
typedef struct OkgfPngReadContext {
    void *png, *info;
    const uint8_t *palette_rgb;
    int32_t palette_count;
    const uint8_t *source_data;
    int32_t source_cursor, source_size;
    int32_t width, height;
} OkgfPngReadContext;
OkgfPngReadContext *OKGF_CALL OKGR_ReadStart_PNG_Buf(const uint8_t *source, int32_t source_size,
                                                     int32_t *width, int32_t *height);
OkgfPngReadContext *OKGF_CALL OKGR_ReadStart_PNGPAL_Buf(const uint8_t *source, int32_t source_size,
                                                        int32_t *width, int32_t *height,
                                                        int32_t *palette_count);
int32_t OKGF_CALL OKGF_Read_PNG(OkgfPngReadContext *context, void *pixels, int32_t pitch_bytes,
                                int32_t bytes_per_pixel);
int32_t OKGF_CALL OKGF_Read_PNGPAL(OkgfPngReadContext *context, void *pixels, int32_t pitch_bytes,
                                   void *palette_rgba);
void OKGF_CALL okgf_cancel_read_png(OkgfPngReadContext *context);

typedef struct OkgfJpegReadContext {
    void *decoder;
    const uint8_t *source_data;
    int32_t source_size, width, height, channels;
} OkgfJpegReadContext;
OkgfJpegReadContext *OKGF_CALL OKGR_ReadStart_JPEG_Buf(const uint8_t *source, int32_t source_size,
                                                       int32_t *width, int32_t *height);
int32_t OKGF_CALL OKGF_Read_JPEG(OkgfJpegReadContext *context, void *pixels, int32_t pitch_bytes);
void OKGF_CALL okgf_cancel_read_jpeg(OkgfJpegReadContext *context);

typedef struct OkgfPsdReadContext {
    const uint8_t *source_data;
    int32_t source_size;
} OkgfPsdReadContext;
OkgfPsdReadContext *OKGF_CALL OKGR_ReadStart_PSD_Buf(const uint8_t *source, int32_t source_size,
                                                     int32_t *width, int32_t *height);
OkgfPsdReadContext *OKGF_CALL OKGR_ReadStart_PSDPAL_Buf(const uint8_t *source, int32_t source_size,
                                                        int32_t *width, int32_t *height,
                                                        int32_t *palette_count);
int32_t OKGF_CALL OKGF_Read_PSD(OkgfPsdReadContext *context, void *pixels, int32_t pitch_bytes);
int32_t OKGF_CALL OKGF_Read_PSDPAL(OkgfPsdReadContext *context, void *pixels, int32_t pitch_bytes,
                                   void *palette_rgba);
void OKGF_CALL okgf_cancel_read_psd(OkgfPsdReadContext *context);

/* Readers borrow the source. Read or ReadPal consumes both contexts on success
 * or failure. Use okgf_cancel_read to abandon a successful Begin. */
typedef struct OkgfReadContext {
    void *codec_context;
    OkgfImageKind image_kind;
    int32_t width, height, palette_count;
} OkgfReadContext;
SR_IMAGE_API OkgfReadContext *OKGF_CALL OKGF_ReadStart_Buf(const void *source, int32_t source_size,
                                                           int32_t *width, int32_t *height);
SR_IMAGE_API OkgfReadContext *OKGF_CALL
OKGF_ReadStartPal_Buf(const void *source, int32_t source_size, int32_t *width, int32_t *height,
                      int32_t *palette_count, int32_t *bytes_per_pixel);
SR_IMAGE_API int32_t OKGF_CALL OKGF_Read(OkgfReadContext *context, void *pixels,
                                         int32_t pitch_bytes, int32_t bytes_per_pixel);
SR_IMAGE_API int32_t OKGF_CALL OKGF_ReadPal(OkgfReadContext *context, void *pixels,
                                            int32_t pitch_bytes, void *palette_rgba);
SR_IMAGE_API void OKGF_CALL okgf_cancel_read(OkgfReadContext *context);

SR_IMAGE_API int32_t OKGF_CALL OKGF_Write_BMP_File(const char *filename, const void *pixels,
                                                   int32_t pitch_bytes, int32_t width,
                                                   int32_t height);
SR_IMAGE_API int32_t OKGF_CALL OKGF_Write_PNG_File(const char *filename, const void *pixels,
                                                   int32_t pitch_bytes, int32_t width,
                                                   int32_t height);

#ifdef __cplusplus
}
#endif
#endif
