#[compute]

#version 450

// maxComputeWorkGroupInvocations limit of 1024.
layout(local_size_x = 8, local_size_y = 8, local_size_z = 8) in;
layout(set = 0, binding = 0, rgba8) uniform restrict readonly image3D input_image;
layout(set = 0, binding = 1, rgba8) uniform restrict writeonly image3D output_image;

float sampleSafe(ivec3 p, ivec3 s) {
    ivec3 neighbor = clamp(p, ivec3(0), s - 1);
    return imageLoad(input_image, neighbor).r;
}

void main() {
    ivec3 size = imageSize(input_image);
    ivec3 pixel = ivec3(gl_GlobalInvocationID.xyz);

    if (any(greaterThanEqual(pixel, size))){
        return;
    }

    float total_density = sampleSafe(pixel, size)
        + sampleSafe(pixel + ivec3( 1, 0, 0), size)
        + sampleSafe(pixel + ivec3(-1, 0, 0), size)
        + sampleSafe(pixel + ivec3( 0, 1, 0), size)
        + sampleSafe(pixel + ivec3( 0,-1, 0), size)
        + sampleSafe(pixel + ivec3( 0, 0, 1), size)
        + sampleSafe(pixel + ivec3( 0, 0,-1), size);

    float blurred_density = total_density / 7.0;
    imageStore(output_image, pixel, vec4(blurred_density, 0.0, 0.0, 1.0));
}