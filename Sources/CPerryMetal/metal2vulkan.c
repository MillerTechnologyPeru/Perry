#define _GNU_SOURCE
#include <dlfcn.h>
#include <limits.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "perry_metal.h"

// libmetal2vulkan.so, opened the first time Metal is asked for a device and
// kept for the life of the process.

/// The ABI these declarations are of, and the oldest that still serves:
/// what a later version adds is bound where the library has it.
#define ABI_VERSION 11
#define ABI_VERSION_OLDEST 9

static pthread_once_t once = PTHREAD_ONCE_INIT;
static perry_m2v table;
static const perry_m2v *loaded;
static char error[PATH_MAX + 256];

static void *open_library(void) {
    const char *setting = getenv("PERRY_METAL2VULKAN");
    if (setting && *setting) {
        void *library = dlopen(setting, RTLD_NOW | RTLD_LOCAL);
        if (!library)
            snprintf(error, sizeof(error), "cannot open %s: %s", setting, dlerror());
        return library;
    }
    // Beside this provider, as a port ships it.
    Dl_info info;
    if (dladdr((void *)perry_metal2vulkan, &info) && info.dli_fname) {
        char path[PATH_MAX];
        snprintf(path, sizeof(path), "%s", info.dli_fname);
        char *slash = strrchr(path, '/');
        if (slash) {
            snprintf(slash + 1, sizeof(path) - (size_t)(slash + 1 - path), "libmetal2vulkan.so");
            void *library = dlopen(path, RTLD_NOW | RTLD_LOCAL);
            if (library)
                return library;
        }
    }
    void *library = dlopen("libmetal2vulkan.so", RTLD_NOW | RTLD_LOCAL);
    if (!library)
        snprintf(error, sizeof(error), "cannot open libmetal2vulkan.so: %s", dlerror());
    return library;
}

static void load(void) {
    // metal2vulkan needs 8- and 16-bit storage. Mesa's Turnip has both on
    // every Adreno 6xx, but leaves them off for some (the 618) unless it's
    // told otherwise, and the device would then be the CPU. Other drivers
    // don't read this.
    setenv("FD_DEV_FEATURES", "storage_16bit=1:storage_8bit=1", 0);
    void *library = open_library();
    if (!library)
        return;
    uint32_t (*abi_version)(void) = (uint32_t (*)(void))dlsym(library, "m2v_abi_version");
    uint32_t version = abi_version ? abi_version() : 0;
    if (version < ABI_VERSION_OLDEST || version > ABI_VERSION) {
        snprintf(error, sizeof(error), "libmetal2vulkan.so has ABI version %u; Perry needs %u to %u", version,
                 ABI_VERSION_OLDEST, ABI_VERSION);
        return;
    }
#define BIND(name)                                                                                   \
    if (!(*(void **)&table.name = dlsym(library, "m2v_" #name))) {                                    \
        snprintf(error, sizeof(error), "libmetal2vulkan.so has no m2v_" #name);                      \
        return;                                                                                      \
    }
    BIND(string_free)
    BIND(copy_all_devices)
    BIND(device_release)
    BIND(device_name)
    BIND(device_properties_get)
    BIND(device_supports_family)
    BIND(device_supports_texture_sample_count)
    BIND(device_new_buffer)
    BIND(buffer_release)
    BIND(buffer_length)
    BIND(buffer_contents)
    BIND(buffer_did_modify_range)
    BIND(device_new_library_with_data)
    BIND(library_release)
    BIND(library_function_names)
    BIND(strings_free)
    BIND(library_new_function_with_name)
    BIND(library_new_function_with_constant_values)
    BIND(function_release)
    BIND(function_name)
    BIND(function_type)
    BIND(device_new_compute_pipeline_state_with_function)
    BIND(compute_pipeline_release)
    BIND(compute_pipeline_max_total_threads_per_threadgroup)
    BIND(compute_pipeline_thread_execution_width)
    BIND(compute_pipeline_static_threadgroup_memory_length)
    BIND(device_new_command_queue)
    BIND(command_queue_release)
    BIND(command_queue_command_buffer)
    BIND(command_buffer_release)
    BIND(command_buffer_commit)
    BIND(command_buffer_wait_until_scheduled)
    BIND(command_buffer_wait_until_completed)
    BIND(command_buffer_status)
    BIND(command_buffer_error)
    BIND(command_buffer_add_scheduled_handler)
    BIND(command_buffer_add_completed_handler)
    BIND(command_buffer_compute_command_encoder)
    BIND(compute_encoder_release)
    BIND(compute_encoder_set_compute_pipeline_state)
    BIND(compute_encoder_set_buffer)
    BIND(compute_encoder_set_buffer_offset)
    BIND(compute_encoder_set_bytes)
    BIND(compute_encoder_set_threadgroup_memory_length)
    BIND(compute_encoder_dispatch_threads)
    BIND(compute_encoder_dispatch_threadgroups)
    BIND(compute_encoder_end)
    BIND(device_new_texture)
    BIND(texture_release)
    BIND(texture_descriptor_get)
    BIND(texture_replace_region)
    BIND(texture_get_bytes)
    BIND(texture_new_view)
    BIND(device_new_sampler_state)
    BIND(sampler_state_release)
    BIND(device_new_depth_stencil_state)
    BIND(depth_stencil_state_release)
    BIND(device_new_render_pipeline_state)
    BIND(render_pipeline_release)
    BIND(command_buffer_render_command_encoder)
    BIND(render_encoder_release)
    BIND(render_encoder_set_render_pipeline_state)
    BIND(render_encoder_set_vertex_buffer)
    BIND(render_encoder_set_vertex_buffer_offset)
    BIND(render_encoder_set_vertex_bytes)
    BIND(render_encoder_set_vertex_texture)
    BIND(render_encoder_set_vertex_sampler_state)
    BIND(render_encoder_set_fragment_buffer)
    BIND(render_encoder_set_fragment_buffer_offset)
    BIND(render_encoder_set_fragment_bytes)
    BIND(render_encoder_set_fragment_texture)
    BIND(render_encoder_set_fragment_sampler_state)
    BIND(render_encoder_set_viewport)
    BIND(render_encoder_set_scissor_rect)
    BIND(render_encoder_set_cull_mode)
    BIND(render_encoder_set_front_facing_winding)
    BIND(render_encoder_set_triangle_fill_mode)
    BIND(render_encoder_set_depth_stencil_state)
    BIND(render_encoder_set_stencil_reference_values)
    BIND(render_encoder_set_blend_color)
    BIND(render_encoder_set_depth_bias)
    BIND(render_encoder_set_visibility_result_mode)
    BIND(render_encoder_draw_primitives)
    BIND(render_encoder_draw_indexed_primitives)
    BIND(render_encoder_draw_primitives_indirect)
    BIND(render_encoder_draw_indexed_primitives_indirect)
    BIND(render_encoder_end)
    BIND(command_buffer_blit_command_encoder)
    BIND(blit_encoder_release)
    BIND(blit_encoder_copy_buffer_to_buffer)
    BIND(blit_encoder_copy_buffer_to_texture)
    BIND(blit_encoder_copy_texture_to_buffer)
    BIND(blit_encoder_copy_texture_to_texture)
    BIND(blit_encoder_generate_mipmaps)
    BIND(blit_encoder_fill_buffer)
    BIND(blit_encoder_synchronize_resource)
    BIND(blit_encoder_end)
    BIND(function_vertex_attributes)
    BIND(attributes_free)
    BIND(render_pipeline_reflection)
    BIND(compute_pipeline_reflection)
    BIND(reflection_free)
    BIND(compute_encoder_set_texture)
    BIND(compute_encoder_memory_barrier)
    BIND(compute_encoder_dispatch_threadgroups_indirect)
    BIND(compute_encoder_set_sampler_state)
#undef BIND
    // Version 10's, which a version 9 library leaves NULL.
#define BIND_FROM(since, name)                                                                       \
    if (version >= since)                                                                            \
        *(void **)&table.name = dlsym(library, "m2v_" #name);
    BIND_FROM(10, device_new_argument_encoder_with_arguments)
    BIND_FROM(10, function_new_argument_encoder_with_buffer_index)
    BIND_FROM(10, argument_encoder_new_for_buffer_at_index)
    BIND_FROM(10, argument_encoder_release)
    BIND_FROM(10, argument_encoder_encoded_length)
    BIND_FROM(10, argument_encoder_alignment)
    BIND_FROM(10, argument_encoder_set_argument_buffer)
    BIND_FROM(10, argument_encoder_set_argument_buffer_array_element)
    BIND_FROM(10, argument_encoder_set_buffer)
    BIND_FROM(10, argument_encoder_set_texture)
    BIND_FROM(10, argument_encoder_set_sampler_state)
    BIND_FROM(10, argument_encoder_constant_data)
    BIND_FROM(10, buffer_gpu_address)
    BIND_FROM(10, texture_gpu_resource_id)
    BIND_FROM(10, sampler_state_gpu_resource_id)
    BIND_FROM(10, render_encoder_use_resource)
    BIND_FROM(10, compute_encoder_use_resource)
    BIND_FROM(11, device_new_dma_buf_texture)
#undef BIND_FROM
    loaded = &table;
}

const perry_m2v *perry_metal2vulkan(void) {
    pthread_once(&once, load);
    return loaded;
}

const char *perry_metal2vulkan_error(void) {
    pthread_once(&once, load);
    return error[0] ? error : NULL;
}

void perry_m2v_canonical_render_descriptor(const perry_m2v_render_pipeline_descriptor *in,
                                           perry_m2v_render_pipeline_descriptor *out) {
    memset(out, 0, sizeof(*out));
    for (int i = 0; i < 8; i++) {
        const perry_m2v_color_attachment *from = &in->color_attachments[i];
        perry_m2v_color_attachment *to = &out->color_attachments[i];
        to->pixel_format = from->pixel_format;
        to->blending_enabled = from->blending_enabled;
        to->source_rgb_blend_factor = from->source_rgb_blend_factor;
        to->destination_rgb_blend_factor = from->destination_rgb_blend_factor;
        to->rgb_blend_operation = from->rgb_blend_operation;
        to->source_alpha_blend_factor = from->source_alpha_blend_factor;
        to->destination_alpha_blend_factor = from->destination_alpha_blend_factor;
        to->alpha_blend_operation = from->alpha_blend_operation;
        to->write_mask = from->write_mask;
    }
    out->depth_attachment_pixel_format = in->depth_attachment_pixel_format;
    out->stencil_attachment_pixel_format = in->stencil_attachment_pixel_format;
    out->raster_sample_count = in->raster_sample_count;
    out->alpha_to_coverage_enabled = in->alpha_to_coverage_enabled;
    out->alpha_to_one_enabled = in->alpha_to_one_enabled;
    out->rasterization_enabled = in->rasterization_enabled;
    out->input_primitive_topology = in->input_primitive_topology;
    out->has_vertex_descriptor = in->has_vertex_descriptor;
    for (int i = 0; i < 31; i++) {
        out->attributes[i].format = in->attributes[i].format;
        out->attributes[i].offset = in->attributes[i].offset;
        out->attributes[i].buffer_index = in->attributes[i].buffer_index;
        out->layouts[i].stride = in->layouts[i].stride;
        out->layouts[i].step_function = in->layouts[i].step_function;
        out->layouts[i].step_rate = in->layouts[i].step_rate;
    }
}
