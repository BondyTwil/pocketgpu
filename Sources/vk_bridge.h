// C entry points for the Vulkan RPC receiver (vk/remote/server.c and vk/remote/bw.c).
#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

// Start the Vulkan RPC TCP receiver on host:port (blocks until failure; call on a background thread).
int vkr_serve(const char * host, int port);

// Optional MetalFX spatial upscaler callback (1.5x). Register before calling vkr_serve.
typedef int (*vkr_upscale_fn)(const uint8_t * src, uint32_t w, uint32_t h, uint32_t stride,
                              uint8_t * dst, uint32_t dw, uint32_t dh, uint32_t dstride);
void vkr_set_upscaler(vkr_upscale_fn fn);

// App lifecycle state: 0 active, 1 inactive, 2 background.
void vkr_set_paused(int on);

// Guided Access status (1 if enabled).
void vkr_set_guided(int on);

// ProcessInfo.thermalState raw value (0..3).
void vkr_set_thermal(int state);

// Receiver counters for UI.
uint64_t vkr_ops_total(void);
int vkr_clients(void);
uint64_t vkr_frames_total(void);

// Live preview frame toggle and retrieval.
void vkr_set_preview(int on);
int vkr_latest_frame(uint8_t * buf, int cap, uint64_t * serial);

// Append a line to the receiver log.
void vkr_note(const char * line);

// Optional Ethernet bandwidth probe server (vk/remote/bw.c).
int vkr_bw_serve(const char * host, int port);

// Pipeline cache directory and enable/disable toggle. Call before vkr_serve.
void vkr_set_pcache_dir(const char * dir);
void vkr_set_pcache(int on);

#ifdef __cplusplus
}
#endif
