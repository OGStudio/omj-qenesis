#include <hl.h>

/**
 * The natives of the `openal` library's EFX and OpenAL Soft extensions, for an HL/C program
 * linked against Apple's OpenAL framework, whose headers declare none of them, so
 * `libs/openal/openal.c` leaves them out; Heaps and `qenesis.audio.stream.StreamingOutput`
 * reference them.
 *
 * Every one fails with the error `openal.c` raises for an extension it could not load. Callers
 * check `ALC.isExtensionPresent` before they use one, and Apple's OpenAL reports none of these
 * extensions, so on a working path they are never called. Heaps' reverb and low-pass effects
 * need EFX and are unavailable on iOS.
 */

#define UNSUPPORTED hl_error("Unsupported extension function")

typedef struct _alc_device alc_device;
typedef struct _alc_context alc_context;

/** Setting the thread-local context is unavailable on iOS. */
HL_PRIM bool openal_alc_set_thread_context(alc_context *context) { UNSUPPORTED; return false; }
/** Reading the thread-local context is unavailable on iOS. */
HL_PRIM alc_context *openal_alc_get_thread_context(void) { UNSUPPORTED; return NULL; }

/** Opening a loopback device is unavailable on iOS. */
HL_PRIM alc_device *openal_alc_loopback_open_device_soft(vbyte *name) { UNSUPPORTED; return NULL; }
/** Querying loopback formats is unavailable on iOS. */
HL_PRIM bool openal_alc_is_render_format_supported_soft(alc_device *device, int freq, int channels, int type) { UNSUPPORTED; return false; }
/** Rendering loopback samples is unavailable on iOS. */
HL_PRIM void openal_alc_render_samples_soft(alc_device *device, vbyte *buffer, int samples) { UNSUPPORTED; }

/** Pausing the device is unavailable on iOS. */
HL_PRIM void openal_alc_device_pause_soft(alc_device *device) { UNSUPPORTED; }
/** Resuming the device is unavailable on iOS. */
HL_PRIM void openal_alc_device_resume_soft(alc_device *device) { UNSUPPORTED; }

/** Reading an indexed device string is unavailable on iOS. */
HL_PRIM vbyte *openal_alc_get_stringi_soft(alc_device *device, int param, int index) { UNSUPPORTED; return NULL; }
/** Resetting the device is unavailable on iOS. */
HL_PRIM bool openal_alc_reset_device_soft(alc_device *device, vbyte *attribs) { UNSUPPORTED; return false; }
/** Reading 64-bit device attributes is unavailable on iOS. */
HL_PRIM void openal_alc_get_integer64v_soft(alc_device *device, int param, int size, vbyte *values) { UNSUPPORTED; }
/** Reopening the device is unavailable on iOS. */
HL_PRIM bool openal_alc_reopen_device_soft(alc_device *device, vbyte *name, vbyte *attribs) { UNSUPPORTED; return false; }

/** Generating effects is unavailable on iOS. */
HL_PRIM void openal_al_gen_effects(int n, vbyte *effects) { UNSUPPORTED; }
/** Deleting effects is unavailable on iOS. */
HL_PRIM void openal_al_delete_effects(int n, vbyte *effects) { UNSUPPORTED; }
/** Querying an effect ID is unavailable on iOS. */
HL_PRIM bool openal_al_is_effect(int effect) { UNSUPPORTED; return false; }
/** Setting an integer effect parameter is unavailable on iOS. */
HL_PRIM void openal_al_effecti(int effect, int param, int value) { UNSUPPORTED; }
/** Setting integer effect parameters is unavailable on iOS. */
HL_PRIM void openal_al_effectiv(int effect, int param, vbyte *values) { UNSUPPORTED; }
/** Setting a floating-point effect parameter is unavailable on iOS. */
HL_PRIM void openal_al_effectf(int effect, int param, float value) { UNSUPPORTED; }
/** Setting floating-point effect parameters is unavailable on iOS. */
HL_PRIM void openal_al_effectfv(int effect, int param, vbyte *values) { UNSUPPORTED; }
/** Reading an integer effect parameter is unavailable on iOS. */
HL_PRIM int openal_al_get_effecti(int effect, int param) { UNSUPPORTED; return 0; }
/** Reading integer effect parameters is unavailable on iOS. */
HL_PRIM void openal_al_get_effectiv(int effect, int param, vbyte *values) { UNSUPPORTED; }
/** Reading a floating-point effect parameter is unavailable on iOS. */
HL_PRIM float openal_al_get_effectf(int effect, int param) { UNSUPPORTED; return 0.0f; }
/** Reading floating-point effect parameters is unavailable on iOS. */
HL_PRIM void openal_al_get_effectfv(int effect, int param, vbyte *values) { UNSUPPORTED; }

/** Generating filters is unavailable on iOS. */
HL_PRIM void openal_al_gen_filters(int n, vbyte *filters) { UNSUPPORTED; }
/** Deleting filters is unavailable on iOS. */
HL_PRIM void openal_al_delete_filters(int n, vbyte *filters) { UNSUPPORTED; }
/** Querying a filter ID is unavailable on iOS. */
HL_PRIM bool openal_al_is_filter(int filter) { UNSUPPORTED; return false; }
/** Setting an integer filter parameter is unavailable on iOS. */
HL_PRIM void openal_al_filteri(int filter, int param, int value) { UNSUPPORTED; }
/** Setting integer filter parameters is unavailable on iOS. */
HL_PRIM void openal_al_filteriv(int filter, int param, vbyte *values) { UNSUPPORTED; }
/** Setting a floating-point filter parameter is unavailable on iOS. */
HL_PRIM void openal_al_filterf(int filter, int param, float value) { UNSUPPORTED; }
/** Setting floating-point filter parameters is unavailable on iOS. */
HL_PRIM void openal_al_filterfv(int filter, int param, vbyte *values) { UNSUPPORTED; }
/** Reading an integer filter parameter is unavailable on iOS. */
HL_PRIM int openal_al_get_filteri(int filter, int param) { UNSUPPORTED; return 0; }
/** Reading integer filter parameters is unavailable on iOS. */
HL_PRIM void openal_al_get_filteriv(int filter, int param, vbyte *values) { UNSUPPORTED; }
/** Reading a floating-point filter parameter is unavailable on iOS. */
HL_PRIM float openal_al_get_filterf(int filter, int param) { UNSUPPORTED; return 0.0f; }
/** Reading floating-point filter parameters is unavailable on iOS. */
HL_PRIM void openal_al_get_filterfv(int filter, int param, vbyte *values) { UNSUPPORTED; }

/** Generating auxiliary effect slots is unavailable on iOS. */
HL_PRIM void openal_al_gen_auxiliary_effect_slots(int n, vbyte *slots) { UNSUPPORTED; }
/** Deleting auxiliary effect slots is unavailable on iOS. */
HL_PRIM void openal_al_delete_auxiliary_effect_slots(int n, vbyte *slots) { UNSUPPORTED; }
/** Querying an auxiliary effect slot ID is unavailable on iOS. */
HL_PRIM bool openal_al_is_auxiliary_effect_slot(int slot) { UNSUPPORTED; return false; }
/** Setting an integer auxiliary slot parameter is unavailable on iOS. */
HL_PRIM void openal_al_auxiliary_effect_sloti(int slot, int param, int value) { UNSUPPORTED; }
/** Setting integer auxiliary slot parameters is unavailable on iOS. */
HL_PRIM void openal_al_auxiliary_effect_slotiv(int slot, int param, vbyte *values) { UNSUPPORTED; }
/** Setting a floating-point auxiliary slot parameter is unavailable on iOS. */
HL_PRIM void openal_al_auxiliary_effect_slotf(int slot, int param, float value) { UNSUPPORTED; }
/** Setting floating-point auxiliary slot parameters is unavailable on iOS. */
HL_PRIM void openal_al_auxiliary_effect_slotfv(int slot, int param, vbyte *values) { UNSUPPORTED; }
/** Reading an integer auxiliary slot parameter is unavailable on iOS. */
HL_PRIM int openal_al_get_auxiliary_effect_sloti(int slot, int param) { UNSUPPORTED; return 0; }
/** Reading integer auxiliary slot parameters is unavailable on iOS. */
HL_PRIM void openal_al_get_auxiliary_effect_slotiv(int slot, int param, vbyte *values) { UNSUPPORTED; }
/** Reading a floating-point auxiliary slot parameter is unavailable on iOS. */
HL_PRIM float openal_al_get_auxiliary_effect_slotf(int slot, int param) { UNSUPPORTED; return 0.0f; }
/** Reading floating-point auxiliary slot parameters is unavailable on iOS. */
HL_PRIM void openal_al_get_auxiliary_effect_slotfv(int slot, int param, vbyte *values) { UNSUPPORTED; }
