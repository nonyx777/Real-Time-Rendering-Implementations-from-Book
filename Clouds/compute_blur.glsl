#[compute]

#version 450

// maxComputeWorkGroupInvocations limit of 1024.
layout(local_size_x = 8, local_size_y = 8, local_size_z = 8) in;
layout(set = 0, binding = 0, r32f) uniform restrict readonly image3D input_image;
layout(set = 0, binding = 1, r32f) uniform restrict writeonly image3D output_image;

const ivec3 offsets[7] = ivec3[7](
    ivec3( 0, 0, 0),
    ivec3( 1, 0, 0), ivec3(-1, 0, 0),
    ivec3( 0, 1, 0), ivec3( 0,-1, 0),
    ivec3( 0, 0, 1), ivec3( 0, 0,-1)
);
const float weights[7] = float[7](
    0.4,
    0.1, 0.1,
    0.1, 0.1,
    0.1, 0.1
);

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

    float blurred_density = 0.0;

    for (int i = 0; i < 7; i++){
        float d = sampleSafe(pixel + offsets[i], size);
        blurred_density += d * weights[i];
    }

    imageStore(output_image, pixel, vec4(blurred_density, 0.0, 0.0, 1.0));
}