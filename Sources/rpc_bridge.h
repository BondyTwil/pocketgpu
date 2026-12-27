// Lightweight log buffer and TCP log endpoint for the Vulkan GPU RPC receiver.
// Replaces the legacy llama.cpp/ggml-rpc bridge so the iPad app has zero unused dependencies.
#pragma once
#ifdef __cplusplus
extern "C" {
#endif

// Append one line to the in-memory log buffer (called by vk/remote/server.c and Swift).
void rpc_bridge_log_line(const char * text);

// Copy the trailing portion of the log buffer into buf. Returns bytes written.
int rpc_bridge_log(char * buf, int len);

// Serve the log buffer over TCP on INADDR_ANY:port (blocks forever; run on a background thread).
void rpc_bridge_serve_log(int port);

#ifdef __cplusplus
}
#endif
