// Model I/O without drawing: vertex descriptors, mesh buffers and their
// allocator, the mesh generators and mesh operations, submeshes, materials,
// transforms and animated values, objects, cameras and lights, textures and
// the files asset resolvers find, skeletons and joint animation, and assets
// read from and written to OBJ, PLY, STL and USD files. Numbers are printed
// to four places, so the output is the same wherever the arithmetic agrees
// that far.

#import <Foundation/Foundation.h>
#import <ModelIO/ModelIO.h>
#include <math.h>
#include <stdio.h>

static void say(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
static void say(NSString *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    NSString *line = [[NSString alloc] initWithFormat:format arguments:arguments];
    va_end(arguments);
    printf("%s\n", line.UTF8String);
    fflush(stdout);
}

static NSString *num(float value) {
    if (isnan(value)) return @"nan";
    if (fabsf(value) < 0.00005f) value = 0;
    return [NSString stringWithFormat:@"%.4f", value];
}

static NSString *v2(vector_float2 v) { return [NSString stringWithFormat:@"(%@, %@)", num(v.x), num(v.y)]; }
static NSString *v3(vector_float3 v) { return [NSString stringWithFormat:@"(%@, %@, %@)", num(v.x), num(v.y), num(v.z)]; }
static NSString *v4(vector_float4 v) { return [NSString stringWithFormat:@"(%@, %@, %@, %@)", num(v.x), num(v.y), num(v.z), num(v.w)]; }

// Sums to three places: a sum of many floats can land either side of a fourth-place rounding boundary.
static NSString *total(float value) {
    if (isnan(value)) return @"nan";
    if (fabsf(value) < 0.0005f) value = 0;
    return [NSString stringWithFormat:@"%.3f", value];
}

static NSString *t4(vector_float4 v) { return [NSString stringWithFormat:@"(%@, %@, %@, %@)", total(v.x), total(v.y), total(v.z), total(v.w)]; }

static NSString *m4(matrix_float4x4 m) {
    return [NSString stringWithFormat:@"[%@ %@ %@ %@]", v4(m.columns[0]), v4(m.columns[1]), v4(m.columns[2]), v4(m.columns[3])];
}

static NSString *box(MDLAxisAlignedBoundingBox b) { return [NSString stringWithFormat:@"%@..%@", v3(b.minBounds), v3(b.maxBounds)]; }

// MARK: Meshes

/// The components of vertex `index` of an attribute, as floats.
static vector_float4 component(MDLVertexAttributeData *data, NSUInteger index) {
    const uint8_t *start = (const uint8_t *)data.dataStart + index * data.stride;
    vector_float4 value = {0, 0, 0, 1};
    switch (data.format) {
    case MDLVertexFormatFloat4: value.w = ((const float *)start)[3];
    case MDLVertexFormatFloat3: value.z = ((const float *)start)[2];
    case MDLVertexFormatFloat2: value.y = ((const float *)start)[1];
    case MDLVertexFormatFloat: value.x = ((const float *)start)[0]; break;
    default: break;
    }
    return value;
}

static void describeAttribute(MDLMesh *mesh, NSString *name, NSUInteger vertices) {
    MDLVertexAttributeData *data = [mesh vertexAttributeDataForAttributeNamed:name];
    if (!data) {
        say(@"  %@: none", name);
        return;
    }
    vector_float4 sum = 0, magnitude = 0;
    for (NSUInteger index = 0; index < vertices; index++) {
        vector_float4 value = component(data, index);
        sum += value;
        magnitude += vector_abs(value);
    }
    NSMutableArray *first = [NSMutableArray array];
    for (NSUInteger index = 0; index < MIN(mesh.vertexCount, 3); index++) [first addObject:v4(component(data, index))];
    say(@"  %@: format 0x%lx stride %lu, first %@, sum %@, |sum| %@", name, (unsigned long)data.format,
        (unsigned long)data.stride, [first componentsJoinedByString:@" "], t4(sum), t4(magnitude));
}

static uint32_t indexAt(const void *indices, MDLIndexBitDepth depth, NSUInteger index) {
    switch (depth) {
    case MDLIndexBitDepthUInt8: return ((const uint8_t *)indices)[index];
    case MDLIndexBitDepthUInt16: return ((const uint16_t *)indices)[index];
    default: return ((const uint32_t *)indices)[index];
    }
}

static void describeSubmesh(MDLSubmesh *submesh) {
    MDLMeshBufferMap *map = [submesh.indexBuffer map];
    unsigned long long sum = 0;
    NSMutableArray *first = [NSMutableArray array];
    for (NSUInteger index = 0; index < submesh.indexCount; index++) {
        uint32_t value = indexAt(map.bytes, submesh.indexType, index);
        sum += value;
        if (index < 6) [first addObject:@(value)];
    }
    say(@"  submesh %@: %lu indices of %lu bits, geometry %ld, material %@, first %@, sum %llu",
        submesh.name.length ? submesh.name : @"-", (unsigned long)submesh.indexCount, (unsigned long)submesh.indexType,
        (long)submesh.geometryType, submesh.material ? submesh.material.name : @"none",
        [first componentsJoinedByString:@" "], sum);
}

// Sums the attributes of the first `vertices`, those Model I/O wrote.
static void describeVertices(NSString *label, MDLMesh *mesh, NSUInteger vertices) {
    say(@"%@: %lu vertices, %lu buffers, %lu submeshes, bounds %@", label, (unsigned long)mesh.vertexCount,
        (unsigned long)mesh.vertexBuffers.count, (unsigned long)mesh.submeshes.count, box(mesh.boundingBox));
    NSMutableArray *attributes = [NSMutableArray array];
    for (MDLVertexAttribute *attribute in mesh.vertexDescriptor.attributes) {
        if (attribute.format == MDLVertexFormatInvalid) continue;
        [attributes addObject:[NSString stringWithFormat:@"%@ 0x%lx +%lu [%lu]", attribute.name, (unsigned long)attribute.format,
                               (unsigned long)attribute.offset, (unsigned long)attribute.bufferIndex]];
    }
    NSMutableArray *strides = [NSMutableArray array];
    for (MDLVertexBufferLayout *layout in mesh.vertexDescriptor.layouts) {
        if (layout.stride) [strides addObject:@(layout.stride)];
    }
    say(@"  layout: %@; strides %@", [attributes componentsJoinedByString:@", "], [strides componentsJoinedByString:@" "]);
    for (NSString *name in @[MDLVertexAttributePosition, MDLVertexAttributeNormal, MDLVertexAttributeTextureCoordinate,
                             MDLVertexAttributeTangent, MDLVertexAttributeBitangent]) {
        if ([mesh.vertexDescriptor attributeNamed:name]) describeAttribute(mesh, name, vertices);
    }
    for (MDLSubmesh *submesh in mesh.submeshes) describeSubmesh(submesh);
}

static void describeMesh(NSString *label, MDLMesh *mesh) {
    describeVertices(label, mesh, mesh.vertexCount);
}

static void vertexDescriptors(void) {
    say(@"== vertex descriptors");
    MDLVertexDescriptor *descriptor = [[MDLVertexDescriptor alloc] init];
    say(@"new: %lu attributes, %lu layouts, first format 0x%lx", (unsigned long)descriptor.attributes.count,
        (unsigned long)descriptor.layouts.count, (unsigned long)descriptor.attributes[0].format);
    descriptor.attributes[0].name = MDLVertexAttributePosition;
    descriptor.attributes[0].format = MDLVertexFormatFloat3;
    descriptor.attributes[1].name = MDLVertexAttributeNormal;
    descriptor.attributes[1].format = MDLVertexFormatHalf4;
    descriptor.attributes[2].name = MDLVertexAttributeTextureCoordinate;
    descriptor.attributes[2].format = MDLVertexFormatUShort2Normalized;
    descriptor.attributes[2].bufferIndex = 1;
    descriptor.attributes[3].name = MDLVertexAttributeColor;
    descriptor.attributes[3].format = MDLVertexFormatUChar4Normalized;
    descriptor.attributes[3].bufferIndex = 1;
    [descriptor setPackedOffsets];
    [descriptor setPackedStrides];
    for (NSUInteger index = 0; index < 4; index++) {
        MDLVertexAttribute *attribute = descriptor.attributes[index];
        say(@"packed %@: offset %lu buffer %lu", attribute.name, (unsigned long)attribute.offset, (unsigned long)attribute.bufferIndex);
    }
    say(@"strides %lu %lu %lu", (unsigned long)descriptor.layouts[0].stride, (unsigned long)descriptor.layouts[1].stride,
        (unsigned long)descriptor.layouts[2].stride);

    MDLVertexAttribute *weights = [[MDLVertexAttribute alloc] initWithName:MDLVertexAttributeJointWeights
                                                                    format:MDLVertexFormatFloat4 offset:0 bufferIndex:2];
    say(@"attribute: time %@, initialization %@", num((float)weights.time), v4(weights.initializationValue));
    [descriptor addOrReplaceAttribute:weights];
    say(@"added: %@ at %lu", [descriptor attributeNamed:MDLVertexAttributeJointWeights].name,
        (unsigned long)[descriptor.attributes indexOfObject:weights]);
    MDLVertexAttribute *color = [[MDLVertexAttribute alloc] initWithName:MDLVertexAttributeColor
                                                                  format:MDLVertexFormatFloat4 offset:0 bufferIndex:3];
    [descriptor addOrReplaceAttribute:color];
    say(@"replaced color: format 0x%lx buffer %lu", (unsigned long)[descriptor attributeNamed:MDLVertexAttributeColor].format,
        (unsigned long)[descriptor attributeNamed:MDLVertexAttributeColor].bufferIndex);
    [descriptor removeAttributeNamed:MDLVertexAttributeNormal];
    say(@"removed normal: %@, slot 1 format 0x%lx", [descriptor attributeNamed:MDLVertexAttributeNormal] ? @"still there" : @"gone",
        (unsigned long)descriptor.attributes[1].format);

    MDLVertexDescriptor *copy = [descriptor copy];
    copy.attributes[0].offset = 99;
    say(@"copy is separate: %lu %lu", (unsigned long)descriptor.attributes[0].offset, (unsigned long)copy.attributes[0].offset);
    MDLVertexDescriptor *again = [[MDLVertexDescriptor alloc] initWithVertexDescriptor:descriptor];
    say(@"initWithVertexDescriptor: position format 0x%lx", (unsigned long)[again attributeNamed:MDLVertexAttributePosition].format);
    [descriptor reset];
    say(@"reset: position %@, stride %lu", [descriptor attributeNamed:MDLVertexAttributePosition] ? @"kept" : @"gone",
        (unsigned long)descriptor.layouts[0].stride);
}

static void buffers(void) {
    say(@"== buffers");
    MDLMeshBufferDataAllocator *allocator = [[MDLMeshBufferDataAllocator alloc] init];
    id<MDLMeshBuffer> buffer = [allocator newBuffer:16 type:MDLMeshBufferTypeVertex];
    say(@"new buffer: length %lu type %lu", (unsigned long)buffer.length, (unsigned long)buffer.type);
    float values[2] = {1.5f, -2.25f};
    [buffer fillData:[NSData dataWithBytes:values length:sizeof values] offset:4];
    const float *floats = (const float *)[buffer map].bytes;
    say(@"filled: %@ %@ %@ %@", num(floats[0]), num(floats[1]), num(floats[2]), num(floats[3]));
    uint16_t indices[3] = {2, 1, 0};
    MDLMeshBufferData *data = [[MDLMeshBufferData alloc] initWithType:MDLMeshBufferTypeIndex
                                                                 data:[NSData dataWithBytes:indices length:sizeof indices]];
    say(@"data buffer: length %lu type %lu data %lu", (unsigned long)data.length, (unsigned long)data.type, (unsigned long)data.data.length);
    id<MDLMeshBufferZone> zone = [allocator newZone:256];
    say(@"zone: capacity %lu", (unsigned long)zone.capacity);
    id<MDLMeshBuffer> fromZone = [allocator newBufferFromZone:zone length:8 type:MDLMeshBufferTypeIndex];
    say(@"from zone: length %lu, zone %@", (unsigned long)fromZone.length, fromZone.zone == zone ? @"same" : @"other");
    id<MDLMeshBuffer> copy = [(id)buffer copy];
    ((float *)[buffer map].bytes)[0] = 7;
    say(@"copy is separate: %@", num(((const float *)[copy map].bytes)[0]));
}

static MDLMeshBufferDataAllocator *sharedAllocator(void) {
    static MDLMeshBufferDataAllocator *allocator;
    if (!allocator) allocator = [[MDLMeshBufferDataAllocator alloc] init];
    return allocator;
}

static void generators(void) {
    say(@"== generators");
    MDLMeshBufferDataAllocator *a = sharedAllocator();
    describeMesh(@"box", [[MDLMesh alloc] initBoxWithExtent:(vector_float3){2, 1, 0.5} segments:(vector_uint3){2, 1, 1}
                                              inwardNormals:NO geometryType:MDLGeometryTypeTriangles allocator:a]);
    describeMesh(@"inward box", [[MDLMesh alloc] initBoxWithExtent:(vector_float3){1, 1, 1} segments:(vector_uint3){1, 1, 1}
                                                     inwardNormals:YES geometryType:MDLGeometryTypeTriangles allocator:a]);
    describeMesh(@"box quads", [[MDLMesh alloc] initBoxWithExtent:(vector_float3){1, 1, 1} segments:(vector_uint3){1, 2, 1}
                                                    inwardNormals:NO geometryType:MDLGeometryTypeQuads allocator:a]);
    // A sphere has a row of 9 vertices past its last that Model I/O never
    // writes and no triangle uses: they hold whatever the memory did.
    MDLMesh *sphere = [[MDLMesh alloc] initSphereWithExtent:(vector_float3){1, 2, 1} segments:(vector_uint2){8, 6}
                                              inwardNormals:NO geometryType:MDLGeometryTypeTriangles allocator:a];
    describeVertices(@"sphere", sphere, sphere.vertexCount - 9);
    describeMesh(@"hemisphere", [[MDLMesh alloc] initHemisphereWithExtent:(vector_float3){1, 1, 1} segments:(vector_uint2){6, 3}
                                                            inwardNormals:NO cap:YES geometryType:MDLGeometryTypeTriangles allocator:a]);
    describeMesh(@"cylinder", [[MDLMesh alloc] initCylinderWithExtent:(vector_float3){1, 2, 1} segments:(vector_uint2){6, 2}
                                                        inwardNormals:NO topCap:YES bottomCap:YES geometryType:MDLGeometryTypeTriangles allocator:a]);
    describeMesh(@"open cylinder", [[MDLMesh alloc] initCylinderWithExtent:(vector_float3){1, 1, 1} segments:(vector_uint2){5, 1}
                                                             inwardNormals:NO topCap:NO bottomCap:NO geometryType:MDLGeometryTypeTriangles allocator:a]);
    describeMesh(@"capsule", [[MDLMesh alloc] initCapsuleWithExtent:(vector_float3){1, 3, 1} cylinderSegments:(vector_uint2){6, 2}
                                                  hemisphereSegments:3 inwardNormals:NO geometryType:MDLGeometryTypeTriangles allocator:a]);
    describeMesh(@"cone", [[MDLMesh alloc] initConeWithExtent:(vector_float3){1, 2, 1} segments:(vector_uint2){6, 2}
                                                inwardNormals:NO cap:YES geometryType:MDLGeometryTypeTriangles allocator:a]);
    describeMesh(@"plane", [[MDLMesh alloc] initPlaneWithExtent:(vector_float3){2, 0, 1} segments:(vector_uint2){2, 3}
                                                  geometryType:MDLGeometryTypeTriangles allocator:a]);
    describeMesh(@"icosahedron", [[MDLMesh alloc] initIcosahedronWithExtent:(vector_float3){1, 1, 1} inwardNormals:NO
                                                               geometryType:MDLGeometryTypeTriangles allocator:a]);
}

static void operations(void) {
    say(@"== mesh operations");
    MDLMeshBufferDataAllocator *a = sharedAllocator();
    MDLMesh *box = [[MDLMesh alloc] initBoxWithExtent:(vector_float3){1, 1, 1} segments:(vector_uint3){1, 1, 1}
                                        inwardNormals:NO geometryType:MDLGeometryTypeTriangles allocator:a];
    [box removeAttributeNamed:MDLVertexAttributeNormal];
    say(@"normal removed: %@", [box vertexAttributeDataForAttributeNamed:MDLVertexAttributeNormal] ? @"still there" : @"gone");
    [box addNormalsWithAttributeNamed:MDLVertexAttributeNormal creaseThreshold:0];
    describeAttribute(box, MDLVertexAttributeNormal, box.vertexCount);
    [box addNormalsWithAttributeNamed:MDLVertexAttributeNormal creaseThreshold:1];
    describeAttribute(box, MDLVertexAttributeNormal, box.vertexCount);

    MDLMesh *plane = [[MDLMesh alloc] initPlaneWithExtent:(vector_float3){1, 0, 1} segments:(vector_uint2){2, 2}
                                             geometryType:MDLGeometryTypeTriangles allocator:a];
    [plane addTangentBasisForTextureCoordinateAttributeNamed:MDLVertexAttributeTextureCoordinate
                                        normalAttributeNamed:MDLVertexAttributeNormal tangentAttributeNamed:MDLVertexAttributeTangent];
    describeMesh(@"plane with tangents", plane);
    MDLMesh *plane2 = [[MDLMesh alloc] initPlaneWithExtent:(vector_float3){1, 0, 1} segments:(vector_uint2){1, 1}
                                              geometryType:MDLGeometryTypeTriangles allocator:a];
    [plane2 addTangentBasisForTextureCoordinateAttributeNamed:MDLVertexAttributeTextureCoordinate
                                        tangentAttributeNamed:MDLVertexAttributeTangent bitangentAttributeNamed:MDLVertexAttributeBitangent];
    describeMesh(@"plane with tangents and bitangents", plane2);

    [plane flipTextureCoordinatesInAttributeNamed:MDLVertexAttributeTextureCoordinate];
    describeAttribute(plane, MDLVertexAttributeTextureCoordinate, plane.vertexCount);

    MDLMesh *cylinder = [[MDLMesh alloc] initCylinderWithExtent:(vector_float3){1, 1, 1} segments:(vector_uint2){4, 1}
                                                  inwardNormals:NO topCap:YES bottomCap:NO geometryType:MDLGeometryTypeTriangles allocator:a];
    [cylinder makeVerticesUniqueAndReturnError:nil];
    describeMesh(@"unique cylinder", cylinder);

    [box addAttributeWithName:MDLVertexAttributeColor format:MDLVertexFormatFloat4];
    MDLVertexAttributeData *colors = [box vertexAttributeDataForAttributeNamed:MDLVertexAttributeColor];
    say(@"added color: format 0x%lx, first %@", (unsigned long)colors.format, v4(component(colors, 0)));

    for (NSUInteger levels = 1; levels <= 2; levels++) {
        MDLMesh *quads = [[MDLMesh alloc] initBoxWithExtent:(vector_float3){1, 1, 1} segments:(vector_uint3){1, 1, 1}
                                              inwardNormals:NO geometryType:MDLGeometryTypeQuads allocator:a];
        MDLMesh *subdivided = [[MDLMesh alloc] initMeshBySubdividingMesh:quads submeshIndex:0 subdivisionLevels:levels allocator:a];
        describeMesh([NSString stringWithFormat:@"box subdivided %lu", (unsigned long)levels], subdivided);
    }
}

static void submeshes(void) {
    say(@"== submeshes");
    MDLMeshBufferDataAllocator *a = sharedAllocator();
    float positions[] = {0, 0, 0, 1, 0, 0, 1, 1, 0, 0, 1, 0};
    uint16_t indices[] = {0, 1, 2, 0, 2, 3};
    id<MDLMeshBuffer> vertices = [a newBufferWithData:[NSData dataWithBytes:positions length:sizeof positions] type:MDLMeshBufferTypeVertex];
    id<MDLMeshBuffer> indexBuffer = [a newBufferWithData:[NSData dataWithBytes:indices length:sizeof indices] type:MDLMeshBufferTypeIndex];
    MDLMaterial *material = [[MDLMaterial alloc] initWithName:@"red" scatteringFunction:[[MDLScatteringFunction alloc] init]];
    MDLSubmesh *submesh = [[MDLSubmesh alloc] initWithName:@"square" indexBuffer:indexBuffer indexCount:6
                                                 indexType:MDLIndexBitDepthUInt16 geometryType:MDLGeometryTypeTriangles material:material];
    MDLVertexDescriptor *descriptor = [[MDLVertexDescriptor alloc] init];
    descriptor.attributes[0].name = MDLVertexAttributePosition;
    descriptor.attributes[0].format = MDLVertexFormatFloat3;
    descriptor.layouts[0].stride = 12;
    MDLMesh *mesh = [[MDLMesh alloc] initWithVertexBuffer:vertices vertexCount:4 descriptor:descriptor submeshes:@[submesh]];
    describeMesh(@"square", mesh);
    id<MDLMeshBuffer> wide = [submesh indexBufferAsIndexType:MDLIndexBitDepthUInt32];
    const uint32_t *words = (const uint32_t *)[wide map].bytes;
    say(@"as 32 bits: length %lu, %u %u %u", (unsigned long)wide.length, words[0], words[4], words[5]);
    MDLSubmesh *copy = [[MDLSubmesh alloc] initWithMDLSubmesh:submesh indexType:MDLIndexBitDepthUInt32 geometryType:MDLGeometryTypeTriangles];
    describeSubmesh(copy);
    say(@"topology: %@", submesh.topology ? @"some" : @"none");
}

// MARK: Materials

static NSString *property(MDLMaterialProperty *p) {
    if (!p) return @"nil";
    NSString *value;
    switch (p.type) {
    case MDLMaterialPropertyTypeFloat: value = num(p.floatValue); break;
    case MDLMaterialPropertyTypeFloat2: value = v2(p.float2Value); break;
    case MDLMaterialPropertyTypeFloat3: value = v3(p.float3Value); break;
    case MDLMaterialPropertyTypeFloat4: value = v4(p.float4Value); break;
    case MDLMaterialPropertyTypeString: value = p.stringValue; break;
    case MDLMaterialPropertyTypeURL: value = p.URLValue.lastPathComponent; break;
    case MDLMaterialPropertyTypeMatrix44: value = m4(p.matrix4x4); break;
    default: value = @"-"; break;
    }
    return [NSString stringWithFormat:@"%@ semantic %lu type %lu %@", p.name, (unsigned long)p.semantic, (unsigned long)p.type, value];
}

static void materials(void) {
    say(@"== materials");
    MDLPhysicallyPlausibleScatteringFunction *function = [[MDLPhysicallyPlausibleScatteringFunction alloc] init];
    say(@"version %ld", (long)function.version);
    for (NSString *selector in @[@"baseColor", @"emission", @"specular", @"materialIndexOfRefraction", @"interfaceIndexOfRefraction",
                                 @"normal", @"ambientOcclusion", @"ambientOcclusionScale", @"subsurface", @"metallic",
                                 @"specularAmount", @"specularTint", @"roughness", @"anisotropic", @"anisotropicRotation",
                                 @"sheen", @"sheenTint", @"clearcoat", @"clearcoatGloss"]) {
        say(@"  %@: %@", selector, property([function valueForKey:selector]));
    }
    MDLMaterial *material = [[MDLMaterial alloc] initWithName:@"paint" scatteringFunction:function];
    say(@"material %@: %lu properties, face %ld", material.name, (unsigned long)material.count, (long)material.materialFace);
    say(@"by semantic: %@", property([material propertyWithSemantic:MDLMaterialSemanticRoughness]));
    say(@"by name: %@", property([material propertyNamed:@"metallic"]));
    [material setProperty:[[MDLMaterialProperty alloc] initWithName:@"glow" semantic:MDLMaterialSemanticUserDefined
                                                             float3:(vector_float3){1, 0.5, 0.25}]];
    [material setProperty:[[MDLMaterialProperty alloc] initWithName:@"roughness" semantic:MDLMaterialSemanticRoughness float:0.75]];
    say(@"after set: %lu properties, roughness %@, glow %@", (unsigned long)material.count,
        property([material propertyWithSemantic:MDLMaterialSemanticRoughness]), property(material[@"glow"]));
    [material removeProperty:[material propertyNamed:@"glow"]];
    say(@"after remove: %lu properties", (unsigned long)material.count);
    MDLMaterial *derived = [[MDLMaterial alloc] initWithName:@"derived" scatteringFunction:[[MDLScatteringFunction alloc] init]];
    derived.baseMaterial = material;
    say(@"derived: %lu properties, base %@, metallic %@", (unsigned long)derived.count, derived.baseMaterial.name,
        property([derived propertyNamed:@"metallic"]));
    [derived removeAllProperties];
    say(@"derived cleared: %lu, base %lu", (unsigned long)derived.count, (unsigned long)material.count);

    MDLMaterialProperty *p = [[MDLMaterialProperty alloc] initWithName:@"tint" semantic:MDLMaterialSemanticBaseColor float4:(vector_float4){0.2, 0.4, 0.6, 1}];
    say(@"%@", property(p));
    p.floatValue = 0.5;
    say(@"set float: %@", property(p));
    p.stringValue = @"hello";
    say(@"set string: %@", property(p));
    p.URLValue = [NSURL fileURLWithPath:@"/tmp/stone.png"];
    say(@"set URL: %@", property(p));
    say(@"%@", property([[MDLMaterialProperty alloc] initWithName:@"m" semantic:MDLMaterialSemanticNone matrix4x4:matrix_identity_float4x4]));

    MDLTextureSampler *sampler = [[MDLTextureSampler alloc] init];
    say(@"sampler: texture %@, filter %@", sampler.texture ? @"some" : @"none", sampler.hardwareFilter ? @"some" : @"none");
    MDLTextureFilter *filter = [[MDLTextureFilter alloc] init];
    say(@"filter: wrap %lu %lu %lu, min %lu mag %lu mip %lu", (unsigned long)filter.sWrapMode, (unsigned long)filter.tWrapMode,
        (unsigned long)filter.rWrapMode, (unsigned long)filter.minFilter, (unsigned long)filter.magFilter, (unsigned long)filter.mipFilter);
}

// MARK: Transforms and animated values

static void transforms(void) {
    say(@"== transforms");
    MDLTransform *transform = [[MDLTransform alloc] init];
    say(@"identity: %@", m4(transform.matrix));
    [transform setTranslation:(vector_float3){1, 2, 3} forTime:0];
    [transform setTranslation:(vector_float3){3, 2, 1} forTime:2];
    [transform setRotation:(vector_float3){0, (float)M_PI_2, 0} forTime:0];
    [transform setScale:(vector_float3){2, 2, 2} forTime:1];
    NSMutableArray *times = [NSMutableArray array];
    for (NSNumber *time in transform.keyTimes) [times addObject:num(time.floatValue)];
    say(@"key times %@, from %@ to %@", [times componentsJoinedByString:@" "], num((float)transform.minimumTime), num((float)transform.maximumTime));
    say(@"translation at 1: %@", v3([transform translationAtTime:1]));
    say(@"scale at 0.5: %@", v3([transform scaleAtTime:0.5]));
    say(@"at 1: %@", m4([transform localTransformAtTime:1]));
    MDLTransform *fromMatrix = [[MDLTransform alloc] initWithMatrix:[transform localTransformAtTime:0]];
    say(@"decomposed: translation %@ rotation %@ scale %@", v3(fromMatrix.translation), v3(fromMatrix.rotation), v3(fromMatrix.scale));
    [fromMatrix setIdentity];
    say(@"set identity: %@, keys %lu", v3(fromMatrix.translation), (unsigned long)fromMatrix.keyTimes.count);

    say(@"== animated values");
    MDLAnimatedScalar *scalar = [[MDLAnimatedScalar alloc] init];
    [scalar setFloat:1 atTime:0];
    [scalar setFloat:3 atTime:2];
    [scalar setFloat:-1 atTime:4];
    say(@"scalar: %lu samples, %@ %@ %@ %@ %@, interpolation %lu", (unsigned long)scalar.timeSampleCount, num([scalar floatAtTime:-1]),
        num([scalar floatAtTime:1]), num([scalar floatAtTime:3]), num([scalar floatAtTime:5]), num((float)[scalar doubleAtTime:2]),
        (unsigned long)scalar.interpolation);
    scalar.interpolation = MDLAnimatedValueInterpolationConstant;
    say(@"constant: %@ %@", num([scalar floatAtTime:1]), num([scalar floatAtTime:3.5]));
    MDLAnimatedVector3 *vector = [[MDLAnimatedVector3 alloc] init];
    [vector setFloat3:(vector_float3){0, 0, 0} atTime:0];
    [vector setFloat3:(vector_float3){2, 4, 6} atTime:1];
    say(@"vector3 at 0.25: %@", v3([vector float3AtTime:0.25]));
    MDLAnimatedQuaternion *quaternion = [[MDLAnimatedQuaternion alloc] init];
    [quaternion setFloatQuaternion:simd_quaternion(0.0f, (vector_float3){0, 1, 0}) atTime:0];
    [quaternion setFloatQuaternion:simd_quaternion((float)M_PI_2, (vector_float3){0, 1, 0}) atTime:1];
    say(@"quaternion at 0.5: %@", v4([quaternion floatQuaternionAtTime:0.5].vector));
    MDLAnimatedMatrix4x4 *matrix = [[MDLAnimatedMatrix4x4 alloc] init];
    [matrix setFloat4x4:matrix_identity_float4x4 atTime:0];
    say(@"matrix: %lu samples, %@", (unsigned long)matrix.timeSampleCount, m4([matrix float4x4AtTime:3]));
    [scalar clear];
    say(@"cleared: %lu samples", (unsigned long)scalar.timeSampleCount);

    MDLMatrix4x4Array *array = [[MDLMatrix4x4Array alloc] initWithElementCount:2];
    matrix_float4x4 values[2] = {matrix_identity_float4x4, matrix_identity_float4x4};
    values[1].columns[3] = (vector_float4){5, 6, 7, 1};
    [array setFloat4x4Array:values count:2];
    matrix_float4x4 read[2];
    NSUInteger count = [array getFloat4x4Array:read maxCount:2];
    say(@"matrix array: %lu elements, read %lu, second %@", (unsigned long)array.elementCount, (unsigned long)count, v4(read[1].columns[3]));
}

// MARK: Objects, cameras and lights

static void objects(void) {
    say(@"== objects");
    MDLObject *root = [[MDLObject alloc] init];
    root.name = @"root";
    MDLObject *child = [[MDLObject alloc] init];
    child.name = @"child";
    [root addChild:child];
    MDLMesh *leaf = [[MDLMesh alloc] initBoxWithExtent:(vector_float3){1, 1, 1} segments:(vector_uint3){1, 1, 1}
                                         inwardNormals:NO geometryType:MDLGeometryTypeTriangles allocator:sharedAllocator()];
    leaf.name = @"leaf";
    leaf.transform = [[MDLTransform alloc] initWithMatrix:matrix_identity_float4x4];
    [(MDLTransform *)leaf.transform setTranslation:(vector_float3){2, 0, 0} forTime:0];
    [child addChild:leaf];
    say(@"paths: %@ %@ %@", root.path, child.path, leaf.path);
    say(@"lookup: %@ %@ %@, absolute %@, missing %@", [root objectAtPath:@"child/leaf"].name, [root objectAtPath:@"child"].name,
        [child objectAtPath:@"leaf"].name, [root objectAtPath:@"/root/child"] ? @"found" : @"nil",
        [root objectAtPath:@"child/nothing"] ? @"found" : @"nil");
    MDLAsset *holder = [[MDLAsset alloc] init];
    [holder addObject:root];
    say(@"asset lookup: %@ %@ %@", [holder objectAtPath:@"/root/child/leaf"].name, [holder objectAtPath:@"/root"].name,
        [holder objectAtPath:@"root/child"].name);
    say(@"parent of leaf: %@, children of root: %lu", leaf.parent.name, (unsigned long)root.children.count);
    say(@"bounds: root %@, leaf %@", box([root boundingBoxAtTime:0]), box([leaf boundingBoxAtTime:0]));
    say(@"hidden %d", root.hidden);

    say(@"== cameras");
    MDLCamera *camera = [[MDLCamera alloc] init];
    say(@"defaults: near %@ far %@ fov %@ aspect %@ projection %lu", num(camera.nearVisibilityDistance), num(camera.farVisibilityDistance),
        num(camera.fieldOfView), num(camera.sensorAspect), (unsigned long)camera.projection);
    say(@"projection: %@", m4(camera.projectionMatrix));
    camera.fieldOfView = 90;
    camera.sensorAspect = 2;
    camera.nearVisibilityDistance = 1;
    camera.farVisibilityDistance = 11;
    say(@"set: %@", m4(camera.projectionMatrix));

    say(@"== lights");
    MDLLight *light = [[MDLLight alloc] init];
    say(@"light type %lu", (unsigned long)light.lightType);
    MDLPhysicallyPlausibleLight *plausible = [[MDLPhysicallyPlausibleLight alloc] init];
    say(@"plausible: type %lu, lumens %@, inner %@ outer %@, attenuation %@..%@", (unsigned long)plausible.lightType,
        num(plausible.lumens), num(plausible.innerConeAngle), num(plausible.outerConeAngle),
        num(plausible.attenuationStartDistance), num(plausible.attenuationEndDistance));
    MDLAreaLight *area = [[MDLAreaLight alloc] init];
    say(@"area: type %lu, radius %@, aspect %@", (unsigned long)area.lightType, num(area.areaRadius), num(area.aspect));
}

// MARK: Assets

static NSURL *writeFile(NSString *name, NSString *text) {
    NSURL *url = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:name];
    [text writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:nil];
    return url;
}

static void describeObject(MDLObject *object, NSString *indent) {
    NSString *kind = [object isKindOfClass:MDLMesh.class] ? @"mesh" : [object isKindOfClass:MDLCamera.class] ? @"camera"
                   : [object isKindOfClass:MDLLight.class] ? @"light" : @"object";
    say(@"%@%@ %@", indent, kind, object.path);
    if (object.transform) say(@"%@  transform %@", indent, m4(object.transform.matrix));
    if ([object isKindOfClass:MDLMesh.class]) describeMesh([indent stringByAppendingString:@"  geometry"], (MDLMesh *)object);
    for (MDLObject *child in object.children.objects) describeObject(child, [indent stringByAppendingString:@"  "]);
}

static void load(NSString *label, NSURL *url, BOOL preserveTopology) {
    NSError *error = nil;
    MDLAsset *asset = [[MDLAsset alloc] initWithURL:url vertexDescriptor:nil bufferAllocator:sharedAllocator()
                                   preserveTopology:preserveTopology error:&error];
    say(@"%@: %lu objects, bounds %@%@", label, (unsigned long)asset.count, box(asset.boundingBox), error ? @", error" : @"");
    for (NSUInteger index = 0; index < asset.count; index++) describeObject([asset objectAtIndex:index], @"  ");
}

static void assets(void) {
    say(@"== assets");
    for (NSString *extension in @[@"obj", @"ply", @"stl", @"usd", @"usda", @"usdc", @"usdz", @"abc", @"fbx"]) {
        say(@"%@: import %d export %d", extension, [MDLAsset canImportFileExtension:extension], [MDLAsset canExportFileExtension:extension]);
    }
    writeFile(@"sculptor.mtl", @"newmtl clay\nKd 0.8 0.5 0.3\nNs 10\nnewmtl glass\nKd 0.2 0.4 0.9\nd 0.5\n");
    NSURL *obj = writeFile(@"sculptor.obj",
        @"mtllib sculptor.mtl\n"
        @"v 0 0 0\nv 1 0 0\nv 1 1 0\nv 0 1 0\nv 0 0 1\nv 1 0 1\n"
        @"vt 0 0\nvt 1 0\nvt 1 1\nvt 0 1\n"
        @"vn 0 0 1\nvn 0 1 0\n"
        @"g front\nusemtl clay\nf 1/1/1 2/2/1 3/3/1 4/4/1\n"
        @"g floor\nusemtl glass\nf 1/1/2 2/2/2 6/3/2\nf 1/1/2 6/3/2 5/4/2\n");
    load(@"obj", obj, NO);
    load(@"obj with topology", obj, YES);
    NSURL *ply = writeFile(@"sculptor.ply",
        @"ply\nformat ascii 1.0\nelement vertex 4\nproperty float x\nproperty float y\nproperty float z\n"
        @"element face 2\nproperty list uchar int vertex_indices\nend_header\n"
        @"0 0 0\n2 0 0\n2 2 0\n0 2 0\n3 0 1 2\n3 0 2 3\n");
    load(@"ply", ply, NO);
    NSURL *stl = writeFile(@"sculptor.stl",
        @"solid wedge\nfacet normal 0 0 1\nouter loop\nvertex 0 0 0\nvertex 1 0 0\nvertex 0 1 0\nendloop\nendfacet\n"
        @"facet normal 0 0 1\nouter loop\nvertex 1 0 0\nvertex 1 1 0\nvertex 0 1 0\nendloop\nendfacet\nendsolid wedge\n");
    load(@"stl", stl, NO);
    NSURL *usda = writeFile(@"sculptor.usda",
        @"#usda 1.0\n(\n    defaultPrim = \"World\"\n    upAxis = \"Y\"\n)\n\n"
        @"def Xform \"World\"\n{\n    double3 xformOp:translate = (1, 2, 3)\n    uniform token[] xformOpOrder = [\"xformOp:translate\"]\n\n"
        @"    def Mesh \"Tri\"\n    {\n        int[] faceVertexCounts = [3]\n        int[] faceVertexIndices = [0, 1, 2]\n"
        @"        point3f[] points = [(0, 0, 0), (1, 0, 0), (0, 1, 0)]\n    }\n}\n");
    load(@"usda", usda, NO);

    MDLAsset *asset = [[MDLAsset alloc] initWithBufferAllocator:sharedAllocator()];
    MDLMesh *mesh = [[MDLMesh alloc] initBoxWithExtent:(vector_float3){1, 1, 1} segments:(vector_uint3){1, 1, 1}
                                         inwardNormals:NO geometryType:MDLGeometryTypeTriangles allocator:sharedAllocator()];
    mesh.name = @"cube";
    [asset addObject:mesh];
    say(@"made asset: %lu objects, meshes %lu", (unsigned long)asset.count, (unsigned long)[asset childObjectsOfClass:MDLMesh.class].count);
    NSURL *exported = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:@"sculptor-export.obj"];
    NSError *error = nil;
    BOOL saved = [asset exportAssetToURL:exported error:&error];
    NSString *text = [NSString stringWithContentsOfURL:exported encoding:NSUTF8StringEncoding error:nil];
    say(@"exported obj: %d, %lu lines", saved, (unsigned long)[text componentsSeparatedByString:@"\n"].count);
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        if (line.length && ![line hasPrefix:@"#"]) say(@"  %@", line);
    }
    [asset removeObject:mesh];
    say(@"removed: %lu objects", (unsigned long)asset.count);
}

// MARK: Transform stacks

static NSString *times(NSArray<NSNumber *> *values) {
    NSMutableArray *parts = [NSMutableArray array];
    for (NSNumber *value in values) [parts addObject:[NSString stringWithFormat:@"%.4f", value.doubleValue]];
    return [NSString stringWithFormat:@"[%@]", [parts componentsJoinedByString:@" "]];
}

static void describeStack(NSString *label, MDLTransformStack *stack) {
    say(@"%@: %lu ops, key times %@, component %d", label, (unsigned long)stack.count, times(stack.keyTimes),
        [stack conformsToProtocol:@protocol(MDLTransformComponent)]);
    for (id<MDLTransformOp> op in stack.transformOps) {
        NSObject *object = (NSObject *)op;
        MDLAnimatedValue *value = [object valueForKey:@"animatedValue"];
        say(@"  %@ %@%@: %@, op %d, at 0 %@", NSStringFromClass(object.class), op.name, op.IsInverseOp ? @" inverse" : @"",
            NSStringFromClass(value.class), [object conformsToProtocol:@protocol(MDLTransformOp)], m4([op float4x4AtTime:0]));
    }
    for (NSNumber *time in @[@0, @0.5, @1, @2]) {
        say(@"  at %@: %@", time, m4([stack float4x4AtTime:time.doubleValue]));
    }
    matrix_double4x4 wide = [stack double4x4AtTime:1];
    say(@"  double at 1: column 3 (%.4f, %.4f, %.4f, %.4f)", wide.columns[3].x, wide.columns[3].y, wide.columns[3].z, wide.columns[3].w);
    say(@"  matrix %@, local at 2 %@", m4(stack.matrix), m4([stack localTransformAtTime:2]));
}

static void transformStacks(void) {
    say(@"== transform stacks");
    MDLTransformStack *stack = [[MDLTransformStack alloc] init];
    describeStack(@"empty", stack);

    MDLTransformTranslateOp *translate = [stack addTranslateOp:@"move" inverse:NO];
    [translate.animatedValue setFloat3:(vector_float3){1, 2, 3} atTime:0];
    [translate.animatedValue setFloat3:(vector_float3){3, 2, 1} atTime:2];
    MDLTransformRotateXOp *tilt = [stack addRotateXOp:@"tilt" inverse:NO];
    [tilt.animatedValue setFloat:90 atTime:0];
    MDLTransformRotateYOp *turn = [stack addRotateYOp:@"turn" inverse:NO];
    [turn.animatedValue setFloat:0 atTime:0];
    [turn.animatedValue setFloat:180 atTime:1];
    MDLTransformRotateZOp *roll = [stack addRotateZOp:@"roll" inverse:YES];
    [roll.animatedValue setDouble:45 atTime:0];
    MDLTransformRotateOp *rotate = [stack addRotateOp:@"rotate" order:MDLTransformOpRotationOrderZYX inverse:NO];
    [rotate.animatedValue setFloat3:(vector_float3){10, 20, 30} atTime:1];
    MDLTransformScaleOp *scale = [stack addScaleOp:@"scale" inverse:YES];
    [scale.animatedValue setFloat3:(vector_float3){2, 4, 8} atTime:0];
    MDLTransformOrientOp *orient = [stack addOrientOp:@"orient" inverse:NO];
    [orient.animatedValue setFloatQuaternion:simd_quaternion((float)M_PI_2, (vector_float3){0, 0, 1}) atTime:0];
    MDLTransformMatrixOp *offset = [stack addMatrixOp:@"offset" inverse:NO];
    matrix_float4x4 shift = matrix_identity_float4x4;
    shift.columns[3] = (vector_float4){0, 0, -5, 1};
    [offset.animatedValue setFloat4x4:shift atTime:0];
    describeStack(@"stack", stack);

    say(@"same ops: %d %d, same value: %d, missing: %@", stack.transformOps[0] == translate,
        (NSObject *)stack.transformOps[4] == rotate, [stack animatedValueWithName:@"rotate"] == rotate.animatedValue,
        [stack animatedValueWithName:@"nothing"] ? @"found" : @"nil");
    say(@"value of tilt: %@ %d samples, roll precision %lu", num([tilt.animatedValue floatAtTime:0]),
        (int)tilt.animatedValue.timeSampleCount, (unsigned long)roll.animatedValue.precision);

    MDLTransformStack *copy = [stack copy];
    [((MDLTransformTranslateOp *)copy.transformOps[0]).animatedValue setFloat3:(vector_float3){9, 9, 9} atTime:0];
    say(@"copy: %lu ops, copy at 0 %@, original at 0 %@", (unsigned long)copy.count,
        v3([((MDLTransformTranslateOp *)copy.transformOps[0]).animatedValue float3AtTime:0]),
        v3([translate.animatedValue float3AtTime:0]));

    MDLObject *holder = [[MDLObject alloc] init];
    holder.name = @"holder";
    MDLTransformStack *lift = [[MDLTransformStack alloc] init];
    [[lift addTranslateOp:@"lift" inverse:NO].animatedValue setFloat3:(vector_float3){0, 10, 0} atTime:0];
    holder.transform = lift;
    MDLMesh *cube = [[MDLMesh alloc] initBoxWithExtent:(vector_float3){1, 1, 1} segments:(vector_uint3){1, 1, 1}
                                         inwardNormals:NO geometryType:MDLGeometryTypeTriangles allocator:sharedAllocator()];
    cube.name = @"cube";
    [holder addChild:cube];
    say(@"held: bounds %@, global %@", box([holder boundingBoxAtTime:0]),
        m4([MDLTransform globalTransformWithObject:cube atTime:0]));

    NSURL *usda = writeFile(@"arm.usda",
        @"#usda 1.0\n(\n    defaultPrim = \"Arm\"\n    upAxis = \"Y\"\n    startTimeCode = 0\n    endTimeCode = 48\n)\n\n"
        @"def Xform \"Arm\"\n{\n    double3 xformOp:translate.timeSamples = {\n        0: (0, 0, 0),\n        48: (4, 0, 0),\n    }\n"
        @"    float3 xformOp:rotateXYZ = (0, 90, 0)\n    float3 xformOp:scale = (1, 2, 1)\n"
        @"    uniform token[] xformOpOrder = [\"xformOp:translate\", \"xformOp:rotateXYZ\", \"xformOp:scale\"]\n\n"
        @"    def Mesh \"Hand\"\n    {\n        int[] faceVertexCounts = [3]\n        int[] faceVertexIndices = [0, 1, 2]\n"
        @"        point3f[] points = [(0, 0, 0), (1, 0, 0), (0, 1, 0)]\n    }\n}\n");
    MDLAsset *asset = [[MDLAsset alloc] initWithURL:usda vertexDescriptor:nil bufferAllocator:sharedAllocator()
                                   preserveTopology:NO error:nil];
    MDLObject *arm = asset.count ? [asset objectAtIndex:0] : nil;
    say(@"usd arm: transform %@, asset times %.4f..%.4f", arm.transform ? NSStringFromClass([(NSObject *)arm.transform class]) : @"none",
        asset.startTime, asset.endTime);
    if ([(NSObject *)arm.transform isKindOfClass:MDLTransformStack.class]) describeStack(@"usd stack", (MDLTransformStack *)arm.transform);
}

// MARK: Textures

static NSString *bytesSummary(NSData *data) {
    if (!data) return @"nil";
    const uint8_t *bytes = data.bytes;
    unsigned long sum = 0;
    for (NSUInteger i = 0; i < data.length; i++) sum = (sum * 31 + bytes[i]) % 1000003;
    NSMutableString *head = [NSMutableString string];
    for (NSUInteger i = 0; i < MIN(data.length, (NSUInteger)8); i++) [head appendFormat:@"%02x", bytes[i]];
    return [NSString stringWithFormat:@"%lu bytes %@ hash %lu", (unsigned long)data.length, head, sum];
}

static NSString *describeTexture(MDLTexture *texture) {
    if (!texture) return @"nil";
    return [NSString stringWithFormat:@"%@ '%@' %dx%d stride %ld channels %lu encoding %ld cube %d alpha %d",
            NSStringFromClass(texture.class), texture.name, texture.dimensions.x, texture.dimensions.y, (long)texture.rowStride,
            (unsigned long)texture.channelCount, (long)texture.channelEncoding, texture.isCube, texture.hasAlphaValues];
}

static NSString *describeImage(CGImageRef image) {
    if (!image) return @"nil";
    return [NSString stringWithFormat:@"%zux%zu bpc %zu bpp %zu row %zu info 0x%x", CGImageGetWidth(image), CGImageGetHeight(image),
            CGImageGetBitsPerComponent(image), CGImageGetBitsPerPixel(image), CGImageGetBytesPerRow(image),
            (unsigned)CGImageGetBitmapInfo(image)];
}

static NSData *rgba(int width, int height) {
    NSMutableData *data = [NSMutableData dataWithLength:width * height * 4];
    uint8_t *bytes = data.mutableBytes;
    for (int i = 0; i < width * height; i++) {
        bytes[i * 4] = (uint8_t)(i * 16);
        bytes[i * 4 + 1] = (uint8_t)(255 - i * 8);
        bytes[i * 4 + 2] = (uint8_t)(i * 5);
        bytes[i * 4 + 3] = i == 5 ? 128 : 255;
    }
    return data;
}

static void textures(void) {
    say(@"== textures");
    MDLTexture *empty = [[MDLTexture alloc] init];
    say(@"empty: %@, mips %lu, data %@, image %@", describeTexture(empty), (unsigned long)empty.mipLevelCount,
        bytesSummary(empty.texelDataWithTopLeftOrigin), describeImage(empty.imageFromTexture));

    MDLTexture *texture = [[MDLTexture alloc] initWithData:rgba(4, 4) topLeftOrigin:NO name:@"tile" dimensions:(vector_int2){4, 4}
                                                 rowStride:16 channelCount:4 channelEncoding:MDLTextureChannelEncodingUInt8 isCube:NO];
    say(@"data: %@, mips %lu", describeTexture(texture), (unsigned long)texture.mipLevelCount);
    say(@"  top-left %@", bytesSummary(texture.texelDataWithTopLeftOrigin));
    say(@"  bottom-left %@", bytesSummary(texture.texelDataWithBottomLeftOrigin));
    say(@"  level 1 %@, mips %lu", bytesSummary([texture texelDataWithTopLeftOriginAtMipLevel:1 create:YES]),
        (unsigned long)texture.mipLevelCount);
    say(@"  level 2 bottom-left %@", bytesSummary([texture texelDataWithBottomLeftOriginAtMipLevel:2 create:YES]));
    say(@"  image %@", describeImage(texture.imageFromTexture));
    texture.name = @"renamed";
    texture.hasAlphaValues = NO;
    say(@"  set: %@", describeTexture(texture));

    MDLTexture *rgb = [[MDLTexture alloc] initWithData:[NSMutableData dataWithLength:2 * 2 * 3] topLeftOrigin:YES name:@"rgb"
                                            dimensions:(vector_int2){2, 2} rowStride:6 channelCount:3
                                       channelEncoding:MDLTextureChannelEncodingUInt8 isCube:NO];
    say(@"rgb: %@", describeTexture(rgb));

    NSURL *png = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:@"sculptor-tile.png"];
    say(@"write png %d", [texture writeToURL:png]);
    MDLURLTexture *file = [[MDLURLTexture alloc] initWithURL:png name:@"file"];
    say(@"url texture: %@ url %@", describeTexture(file), file.URL.lastPathComponent);
    say(@"  top-left %@", bytesSummary(file.texelDataWithTopLeftOrigin));
    MDLTexture *named = [MDLTexture textureNamed:png.path];
    say(@"named: %@", describeTexture(named));
    say(@"  top-left %@", bytesSummary(named.texelDataWithTopLeftOrigin));
    say(@"named missing: %@", describeTexture([MDLTexture textureNamed:@"sculptor-missing.png"]));
    MDLPathAssetResolver *pathResolver = [[MDLPathAssetResolver alloc] initWithPath:png.URLByDeletingLastPathComponent.path];
    MDLTexture *resolved = [MDLTexture textureNamed:@"sculptor-tile.png" assetResolver:pathResolver];
    say(@"resolved: %@", describeTexture(resolved));
    say(@"  top-left %@", bytesSummary(resolved.texelDataWithTopLeftOrigin));

    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat redValues[] = {1, 0, 0, 1}, blueValues[] = {0, 0, 1, 0.5};
    CGColorRef red = CGColorCreate(space, redValues), blue = CGColorCreate(space, blueValues);
    MDLCheckerboardTexture *checker = [[MDLCheckerboardTexture alloc] initWithDivisions:2 name:@"checker" dimensions:(vector_int2){8, 8}
                                                                           channelCount:4 channelEncoding:MDLTextureChannelEncodingUInt8
                                                                                 color1:red color2:blue];
    say(@"checkerboard: %@ divisions %@", describeTexture(checker), num(checker.divisions));
    say(@"  top-left %@", bytesSummary(checker.texelDataWithTopLeftOrigin));
    say(@"  image %@", describeImage(checker.imageFromTexture));
    const CGFloat *c1 = CGColorGetComponents(checker.color1);
    say(@"  color1 %@ %@ %@ %@", num(c1[0]), num(c1[1]), num(c1[2]), num(c1[3]));

    say(@"gradient: %@", describeTexture([[MDLColorSwatchTexture alloc] initWithColorGradientFrom:red toColor:blue name:@"gradient"
                                                                                 textureDimensions:(vector_int2){4, 16}]));
    say(@"temperature: %@", describeTexture([[MDLColorSwatchTexture alloc] initWithColorTemperatureGradientFrom:2000 toColorTemperature:9000
                                                                                                      name:nil textureDimensions:(vector_int2){1, 8}]));
    CGColorRelease(red);
    CGColorRelease(blue);
    CGColorSpaceRelease(space);
    say(@"scalar noise: %@", describeTexture([[MDLNoiseTexture alloc] initScalarNoiseWithSmoothness:0.5 name:@"scalar"
        textureDimensions:(vector_int2){8, 8} channelCount:1 channelEncoding:MDLTextureChannelEncodingUInt8 grayscale:YES]));
    say(@"vector noise: %@", describeTexture([[MDLNoiseTexture alloc] initVectorNoiseWithSmoothness:0.5 name:@"vector"
        textureDimensions:(vector_int2){8, 8} channelEncoding:MDLTextureChannelEncodingUInt8]));
    say(@"cellular noise: %@", describeTexture([[MDLNoiseTexture alloc] initCellularNoiseWithFrequency:0.25 name:@"cells"
        textureDimensions:(vector_int2){8, 8} channelEncoding:MDLTextureChannelEncodingUInt8]));
    MDLNormalMapTexture *normals = [[MDLNormalMapTexture alloc] initByGeneratingNormalMapWithTexture:checker name:@"normals"
                                                                                         smoothness:0.5 contrast:1];
    say(@"normal map: %@", describeTexture(normals));
    MDLSkyCubeTexture *sky = [[MDLSkyCubeTexture alloc] initWithName:@"sky" channelEncoding:MDLTextureChannelEncodingUInt8
        textureDimensions:(vector_int2){8, 8} turbidity:0.25 sunElevation:0.75 upperAtmosphereScattering:0.5 groundAlbedo:0.25];
    say(@"sky: %@, data %lu bytes", describeTexture(sky), (unsigned long)sky.texelDataWithTopLeftOrigin.length);
    say(@"  turbidity %@ elevation %@ azimuth %@ scattering %@ albedo %@ horizon %@ ground %@", num(sky.turbidity), num(sky.sunElevation),
        num(sky.sunAzimuth), num(sky.upperAtmosphereScattering), num(sky.groundAlbedo), num(sky.horizonElevation),
        sky.groundColor ? @"some" : @"none");
    say(@"  gamma %@ exposure %@ brightness %@ contrast %@ saturation %@ compression %@", num(sky.gamma), num(sky.exposure),
        num(sky.brightness), num(sky.contrast), num(sky.saturation), v2(sky.highDynamicRangeCompression));
    MDLSkyCubeTexture *turned = [[MDLSkyCubeTexture alloc] initWithName:nil channelEncoding:MDLTextureChannelEncodingUInt8
        textureDimensions:(vector_int2){4, 4} turbidity:0.5 sunElevation:0.5 sunAzimuth:1 upperAtmosphereScattering:0.5 groundAlbedo:0.5];
    say(@"turned sky: %@ azimuth %@", describeTexture(turned), num(turned.sunAzimuth));

    MDLTextureSampler *sampler = [[MDLTextureSampler alloc] init];
    say(@"sampler: texture %@, filter %@, transform %@", sampler.texture ? @"some" : @"none", sampler.hardwareFilter ? @"some" : @"none",
        sampler.transform ? @"some" : @"none");
    MDLMaterialProperty *map = [[MDLMaterialProperty alloc] initWithName:@"map" semantic:MDLMaterialSemanticBaseColor textureSampler:sampler];
    sampler.texture = texture;
    sampler.hardwareFilter = [[MDLTextureFilter alloc] init];
    say(@"map: type %lu, same sampler %d, texture %@, same texture %d, filter %@", (unsigned long)map.type,
        map.textureSamplerValue == sampler, map.textureSamplerValue.texture.name, map.textureSamplerValue.texture == texture,
        map.textureSamplerValue.hardwareFilter ? @"some" : @"none");
    MDLMaterialProperty *later = [[MDLMaterialProperty alloc] initWithName:@"later" semantic:MDLMaterialSemanticBaseColor string:@"x.png"];
    later.textureSamplerValue = sampler;
    say(@"later: type %lu, same sampler %d, string %@", (unsigned long)later.type, later.textureSamplerValue == sampler, later.stringValue);
}

// MARK: Resolvers and loaded textures

static NSString *resolution(id<MDLAssetResolver> resolver, NSString *name, NSString *directory) {
    NSURL *url = [resolver resolveAssetNamed:name];
    NSString *path = url.path;
    if (path && [path hasPrefix:directory]) path = [@"$DIR" stringByAppendingString:[path substringFromIndex:directory.length]];
    return [NSString stringWithFormat:@"'%@' can %d url %@", name, [resolver canResolveAssetNamed:name], url ? path : @"nil"];
}

static void resolvers(void) {
    say(@"== resolvers");
    MDLTexture *tile = [[MDLTexture alloc] initWithData:rgba(4, 4) topLeftOrigin:YES name:nil dimensions:(vector_int2){4, 4} rowStride:16
                                           channelCount:4 channelEncoding:MDLTextureChannelEncodingUInt8 isCube:NO];
    [tile writeToURL:[[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:@"sculptor-checker.png"]];
    writeFile(@"sculptor-quad.mtl", @"newmtl skin\nKd 1 1 1\nmap_Kd sculptor-checker.png\nmap_Ks sculptor-missing.png\n");
    NSURL *obj = writeFile(@"sculptor-quad.obj", @"mtllib sculptor-quad.mtl\nv 0 0 0\nv 1 0 0\nv 1 1 0\nvt 0 0\nvt 1 0\nvt 1 1\n"
                                                 @"usemtl skin\nf 1/1 2/2 3/3\n");
    NSString *directory = obj.URLByDeletingLastPathComponent.path;
    MDLAsset *asset = [[MDLAsset alloc] initWithURL:obj vertexDescriptor:nil bufferAllocator:sharedAllocator() preserveTopology:NO error:nil];
    say(@"asset resolver %@", NSStringFromClass([(NSObject *)asset.resolver class]));
    MDLMesh *mesh = asset.count ? (MDLMesh *)[asset objectAtIndex:0] : nil;
    MDLMaterial *material = mesh.submeshes.firstObject.material;
    MDLMaterialProperty *diffuse = [material propertyWithSemantic:MDLMaterialSemanticBaseColor];
    MDLMaterialProperty *specular = [material propertyWithSemantic:MDLMaterialSemanticSpecular];
    say(@"before: diffuse type %lu %@ sampler %@, specular type %lu %@", (unsigned long)diffuse.type, diffuse.stringValue,
        diffuse.textureSamplerValue.texture ? @"textured" : @"bare", (unsigned long)specular.type, specular.stringValue);
    [asset loadTextures];
    MDLTexture *loaded = diffuse.textureSamplerValue.texture;
    say(@"after: diffuse type %lu %@, texture %@", (unsigned long)diffuse.type, diffuse.stringValue, describeTexture(loaded));
    say(@"  top-left %@", bytesSummary(loaded.texelDataWithTopLeftOrigin));
    say(@"  specular type %lu %@, texture %@", (unsigned long)specular.type, specular.stringValue,
        specular.textureSamplerValue.texture ? @"some" : @"none");

    MDLRelativeAssetResolver *relative = [[MDLRelativeAssetResolver alloc] initWithAsset:asset];
    MDLRelativeAssetResolver *bare = [[MDLRelativeAssetResolver alloc] initWithAsset:[[MDLAsset alloc] init]];
    MDLPathAssetResolver *path = [[MDLPathAssetResolver alloc] initWithPath:directory];
    say(@"relative asset same %d, path %@", relative.asset == asset, [path.path isEqual:directory] ? @"$DIR" : path.path);
    for (NSString *name in @[@"sculptor-checker.png", @"sculptor-missing.png", @"sub/x.png", @"/etc/hosts"]) {
        say(@"  relative %@", resolution(relative, name, directory));
        say(@"  bare %@", resolution(bare, name, directory));
        say(@"  path %@", resolution(path, name, directory));
    }
    MDLAsset *other = [[MDLAsset alloc] init];
    other.resolver = path;
    say(@"set resolver same %d", other.resolver == path);
}

// MARK: Skeletons and joint animation

static NSString *describeMatrices(MDLMatrix4x4Array *array) {
    NSMutableArray *parts = [NSMutableArray array];
    matrix_float4x4 values[8];
    NSUInteger count = [array getFloat4x4Array:values maxCount:8];
    for (NSUInteger i = 0; i < count; i++) {
        [parts addObject:[NSString stringWithFormat:@"diag %@ t %@", v4((vector_float4){values[i].columns[0].x, values[i].columns[1].y,
                                                                                           values[i].columns[2].z, values[i].columns[3].w}),
                          v4(values[i].columns[3])]];
    }
    return [NSString stringWithFormat:@"%lu elements, precision %lu, read %lu: %@", (unsigned long)array.elementCount,
            (unsigned long)array.precision, (unsigned long)count, [parts componentsJoinedByString:@"; "]];
}

static NSString *float3s(MDLAnimatedVector3Array *array, NSTimeInterval time) {
    vector_float3 values[8];
    NSUInteger count = [array getFloat3Array:values maxCount:8 atTime:time];
    NSMutableArray *parts = [NSMutableArray array];
    for (NSUInteger i = 0; i < count; i++) [parts addObject:v3(values[i])];
    return [parts componentsJoinedByString:@" "];
}

static NSString *quaternions(MDLAnimatedQuaternionArray *array, NSTimeInterval time) {
    simd_quatf values[8];
    NSUInteger count = [array getFloatQuaternionArray:values maxCount:8 atTime:time];
    NSMutableArray *parts = [NSMutableArray array];
    for (NSUInteger i = 0; i < count; i++) [parts addObject:v4(values[i].vector)];
    return [parts componentsJoinedByString:@" "];
}

static NSString *describeAnimation(MDLPackedJointAnimation *animation) {
    return [NSString stringWithFormat:@"%@ '%@' joints %@, counts %lu %lu %lu, samples %lu %lu %lu, precision %lu %lu %lu",
            NSStringFromClass(animation.class), animation.name, [animation.jointPaths componentsJoinedByString:@","],
            (unsigned long)animation.translations.elementCount, (unsigned long)animation.rotations.elementCount,
            (unsigned long)animation.scales.elementCount, (unsigned long)animation.translations.timeSampleCount,
            (unsigned long)animation.rotations.timeSampleCount, (unsigned long)animation.scales.timeSampleCount,
            (unsigned long)animation.translations.precision, (unsigned long)animation.rotations.precision,
            (unsigned long)animation.scales.precision];
}

static NSString *describeBind(MDLAnimationBindComponent *bind) {
    matrix_double4x4 m = bind.geometryBindTransform;
    return [NSString stringWithFormat:@"skeleton %@, animation %@, joints %@, bind diag %@ t %@", bind.skeleton ? bind.skeleton.name : @"nil",
            bind.jointAnimation ? ((MDLObject *)bind.jointAnimation).name : @"nil",
            bind.jointPaths ? [bind.jointPaths componentsJoinedByString:@","] : @"nil",
            v4((vector_float4){(float)m.columns[0].x, (float)m.columns[1].y, (float)m.columns[2].z, (float)m.columns[3].w}),
            v4((vector_float4){(float)m.columns[3].x, (float)m.columns[3].y, (float)m.columns[3].z, (float)m.columns[3].w})];
}

static void skeletons(void) {
    say(@"== skeletons");
    MDLMatrix4x4Array *array = [[MDLMatrix4x4Array alloc] initWithElementCount:2];
    say(@"array new: %@", describeMatrices(array));
    matrix_float4x4 two[2] = {matrix_identity_float4x4, matrix_identity_float4x4};
    two[0].columns[3] = (vector_float4){1, 2, 3, 1};
    two[1].columns[0].x = 2;
    [array setFloat4x4Array:two count:2];
    say(@"array float: %@", describeMatrices(array));
    matrix_float4x4 one = matrix_identity_float4x4;
    one.columns[3] = (vector_float4){9, 9, 9, 1};
    [array setFloat4x4Array:&one count:1];
    say(@"array short: %@", describeMatrices(array));
    matrix_double4x4 doubles[2] = {matrix_identity_double4x4, matrix_identity_double4x4};
    doubles[1].columns[3] = (vector_double4){0.5, 0.25, 0.125, 1};
    [array setDouble4x4Array:doubles count:2];
    matrix_double4x4 readDoubles[2];
    NSUInteger readCount = [array getDouble4x4Array:readDoubles maxCount:2];
    say(@"array double: %@, double read %lu t %@", describeMatrices(array), (unsigned long)readCount,
        v4((vector_float4){(float)readDoubles[1].columns[3].x, (float)readDoubles[1].columns[3].y, (float)readDoubles[1].columns[3].z, 1}));
    [array clear];
    say(@"array cleared: %@", describeMatrices(array));

    MDLSkeleton *skeleton = [[MDLSkeleton alloc] initWithName:@"skeleton" jointPaths:@[@"a", @"a/b", @"a/b/c"]];
    say(@"skeleton: %@ '%@' path %@ joints %@, components %lu, transform %@", NSStringFromClass(skeleton.class), skeleton.name, skeleton.path,
        [skeleton.jointPaths componentsJoinedByString:@","], (unsigned long)skeleton.components.count, skeleton.transform ? @"some" : @"none");
    say(@"  bind %@", describeMatrices(skeleton.jointBindTransforms));
    say(@"  rest %@", describeMatrices(skeleton.jointRestTransforms));
    matrix_float4x4 three[3] = {matrix_identity_float4x4, matrix_identity_float4x4, matrix_identity_float4x4};
    three[2].columns[3] = (vector_float4){0, 2, 0, 1};
    [skeleton.jointBindTransforms setFloat4x4Array:three count:3];
    say(@"  bind set %@, same object %d", describeMatrices(skeleton.jointBindTransforms),
        skeleton.jointBindTransforms == skeleton.jointBindTransforms);
    MDLSkeleton *skeletonCopy = [skeleton copy];
    say(@"  copy '%@' joints %@, bind %@, same bind %d", skeletonCopy.name, [skeletonCopy.jointPaths componentsJoinedByString:@","],
        describeMatrices(skeletonCopy.jointBindTransforms), skeletonCopy.jointBindTransforms == skeleton.jointBindTransforms);

    MDLPackedJointAnimation *walk = [[MDLPackedJointAnimation alloc] initWithName:@"walk" jointPaths:@[@"a", @"a/b"]];
    say(@"packed: %@, interpolation %lu", describeAnimation(walk), (unsigned long)walk.translations.interpolation);
    say(@"  at 0: translations %@ rotations %@ scales %@", float3s(walk.translations, 0), quaternions(walk.rotations, 0), float3s(walk.scales, 0));
    vector_float3 steps0[2] = {{0, 0, 0}, {0, 1, 0}}, steps1[2] = {{2, 0, 0}, {0, 3, 0}};
    [walk.translations setFloat3Array:steps0 count:2 atTime:0];
    [walk.translations setFloat3Array:steps1 count:2 atTime:1];
    simd_quatf turns[2] = {simd_quaternion(0.0f, (vector_float3){0, 0, 1}), simd_quaternion((float)M_PI_2, (vector_float3){0, 0, 1})};
    [walk.rotations setFloatQuaternionArray:turns count:2 atTime:0];
    vector_double3 sizes[2] = {{1, 1, 1}, {2, 2, 2}};
    [walk.scales setDouble3Array:sizes count:2 atTime:0];
    say(@"  set: %@", describeAnimation(walk));
    say(@"  at 0.5: translations %@ rotations %@ scales %@", float3s(walk.translations, 0.5), quaternions(walk.rotations, 0.5),
        float3s(walk.scales, 0.5));
    say(@"  same arrays %d %d %d", walk.translations == walk.translations, walk.rotations == walk.rotations, walk.scales == walk.scales);
    MDLPackedJointAnimation *walkCopy = [walk copy];
    say(@"  copy: %@, translations at 1 %@, same %d", describeAnimation(walkCopy), float3s(walkCopy.translations, 1),
        walkCopy.translations == walk.translations);

    MDLAnimationBindComponent *bind = [[MDLAnimationBindComponent alloc] init];
    say(@"bind new: %@", describeBind(bind));
    bind.skeleton = skeleton;
    say(@"bind skeleton: %@", describeBind(bind));
    bind.jointAnimation = walk;
    bind.jointPaths = @[@"a/b"];
    matrix_double4x4 offset = matrix_identity_double4x4;
    offset.columns[3] = (vector_double4){0.1, 0.2, 0.3, 1};
    bind.geometryBindTransform = offset;
    say(@"bind set: %@, same skeleton %d, same animation %d", describeBind(bind), bind.skeleton == skeleton, bind.jointAnimation == walk);
    MDLAnimationBindComponent *bindCopy = [bind copy];
    say(@"bind copy: %@, same skeleton %d", describeBind(bindCopy), bindCopy.skeleton == skeleton);
    MDLObject *holder = [[MDLObject alloc] init];
    [holder setComponent:bind forProtocol:@protocol(MDLComponent)];
    say(@"holder: components %lu, found %d", (unsigned long)holder.components.count,
        [holder componentConformingToProtocol:@protocol(MDLComponent)] == bind);

    NSURL *usda = writeFile(@"sculptor-skinned.usda",
        @"#usda 1.0\n(\n    defaultPrim = \"Root\"\n    endTimeCode = 2\n    startTimeCode = 0\n    timeCodesPerSecond = 24\n    upAxis = \"Y\"\n)\n\n"
        @"def SkelRoot \"Root\"\n{\n    def Skeleton \"Skel\" (\n        prepend apiSchemas = [\"SkelBindingAPI\"]\n    )\n    {\n"
        @"        uniform token[] joints = [\"hip\", \"hip/knee\", \"hip/knee/ankle\"]\n"
        @"        uniform matrix4d[] bindTransforms = [((1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (0, 0, 0, 1)), "
        @"((1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (0, 1, 0, 1)), ((1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (0, 2, 0, 1))]\n"
        @"        uniform matrix4d[] restTransforms = [((1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (0, 0, 0, 1)), "
        @"((1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (0, 1, 0, 1)), ((1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (0, 1, 0, 1))]\n"
        @"        rel skel:animationSource = </Root/Skel/Walk>\n\n"
        @"        def SkelAnimation \"Walk\"\n        {\n            uniform token[] joints = [\"hip\", \"hip/knee\", \"hip/knee/ankle\"]\n"
        @"            float3[] translations.timeSamples = {\n                0: [(0, 0, 0), (0, 1, 0), (0, 1, 0)],\n"
        @"                2: [(1, 0, 0), (0, 1, 0), (0, 1, 0)],\n            }\n"
        @"            quatf[] rotations.timeSamples = {\n                0: [(1, 0, 0, 0), (1, 0, 0, 0), (1, 0, 0, 0)],\n"
        @"                2: [(1, 0, 0, 0), (0, 1, 0, 0), (0.70710677, 0, 0, 0.70710677)],\n            }\n"
        @"            half3[] scales = [(1, 1, 1), (1, 1, 1), (2, 2, 2)]\n        }\n    }\n\n"
        @"    def Mesh \"Leg\" (\n        prepend apiSchemas = [\"SkelBindingAPI\"]\n    )\n    {\n"
        @"        int[] faceVertexCounts = [4, 4]\n        int[] faceVertexIndices = [0, 1, 3, 2, 2, 3, 5, 4]\n"
        @"        point3f[] points = [(-0.5, 0, 0), (0.5, 0, 0), (-0.5, 1, 0), (0.5, 1, 0), (-0.5, 2, 0), (0.5, 2, 0)]\n"
        @"        int[] primvars:skel:jointIndices = [0, 0, 0, 0, 0, 1, 0, 1, 1, 2, 1, 2] (\n            elementSize = 2\n"
        @"            interpolation = \"vertex\"\n        )\n"
        @"        float[] primvars:skel:jointWeights = [1, 0, 1, 0, 0.5, 0.5, 0.5, 0.5, 0.25, 0.75, 0.25, 0.75] (\n"
        @"            elementSize = 2\n            interpolation = \"vertex\"\n        )\n"
        @"        matrix4d primvars:skel:geomBindTransform = ((1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (0, 0, 0.5, 1))\n"
        @"        rel skel:skeleton = </Root/Skel>\n    }\n}\n");
    MDLAsset *asset = [[MDLAsset alloc] initWithURL:usda vertexDescriptor:nil bufferAllocator:sharedAllocator() preserveTopology:NO error:nil];
    NSMutableArray<MDLObject *> *pending = [NSMutableArray array];
    for (NSUInteger i = 0; i < asset.count; i++) [pending addObject:[asset objectAtIndex:i]];
    while (pending.count) {
        MDLObject *object = pending.firstObject;
        [pending removeObjectAtIndex:0];
        NSMutableArray *classes = [NSMutableArray array];
        for (id component in object.components) [classes addObject:NSStringFromClass([component class])];
        say(@"usd %@ %@: components %@", object.path, NSStringFromClass(object.class), [classes componentsJoinedByString:@","]);
        if ([object isKindOfClass:MDLSkeleton.class]) {
            MDLSkeleton *found = (MDLSkeleton *)object;
            say(@"  joints %@", [found.jointPaths componentsJoinedByString:@","]);
            say(@"  bind %@", describeMatrices(found.jointBindTransforms));
            say(@"  rest %@", describeMatrices(found.jointRestTransforms));
        }
        for (id component in object.components) {
            if ([component isKindOfClass:MDLAnimationBindComponent.class]) say(@"  %@", describeBind(component));
        }
        id<MDLComponent> generic = [object componentConformingToProtocol:@protocol(MDLComponent)];
        if (generic) say(@"  as MDLComponent: %@", NSStringFromClass([(NSObject *)generic class]));
        if ([object isKindOfClass:MDLMesh.class]) {
            NSMutableArray *names = [NSMutableArray array];
            for (MDLVertexAttribute *attribute in ((MDLMesh *)object).vertexDescriptor.attributes) {
                if (attribute.format != MDLVertexFormatInvalid) [names addObject:[NSString stringWithFormat:@"%@ %lx", attribute.name, (unsigned long)attribute.format]];
            }
            say(@"  attributes %@", [names componentsJoinedByString:@", "]);
        }
        for (MDLObject *child in object.children.objects) [pending addObject:child];
    }
    say(@"usd animations %lu", (unsigned long)asset.animations.objects.count);
    for (MDLObject *object in asset.animations.objects) {
        if (![object isKindOfClass:MDLPackedJointAnimation.class]) { say(@"  %@", NSStringFromClass(object.class)); continue; }
        MDLPackedJointAnimation *found = (MDLPackedJointAnimation *)object;
        say(@"  %@", describeAnimation(found));
        say(@"  at 1: translations %@ rotations %@ scales %@", float3s(found.translations, 1.0 / 24), quaternions(found.rotations, 1.0 / 24),
            float3s(found.scales, 1.0 / 24));
    }
}

// MARK: Voxels, light probes and photometric lights

static NSString *voxel(MDLVoxelIndex i) { return [NSString stringWithFormat:@"(%d %d %d %d)", i.x, i.y, i.z, i.w]; }

static NSString *aabb(MDLAxisAlignedBoundingBox b) { return [NSString stringWithFormat:@"%@..%@", v3(b.minBounds), v3(b.maxBounds)]; }

static int compareVoxels(const void *a, const void *b) {
    const MDLVoxelIndex *x = a, *y = b;
    for (int i = 2; i >= 0; i--) if (x[0][i] != y[0][i]) return x[0][i] < y[0][i] ? -1 : 1;
    return x->w < y->w ? -1 : x->w > y->w;
}

/// Model I/O's indices in an order of its own, here by z, then y, then x, then shell.
static NSData *sortedVoxels(NSData *data) {
    NSMutableData *sorted = [data mutableCopy];
    qsort(sorted.mutableBytes, sorted.length / sizeof(MDLVoxelIndex), sizeof(MDLVoxelIndex), compareVoxels);
    return sorted;
}

static NSString *voxelList(NSData *data) {
    if (!data) return @"nil";
    data = sortedVoxels(data);
    const MDLVoxelIndex *indices = data.bytes;
    NSUInteger count = data.length / sizeof(MDLVoxelIndex);
    long sum = 0;
    for (NSUInteger i = 0; i < count; i++) sum = (sum * 31 + indices[i].x * 7 + indices[i].y * 11 + indices[i].z * 13 + indices[i].w * 17) % 1000003;
    return [NSString stringWithFormat:@"%lu voxels, first %@, hash %ld", (unsigned long)count, count ? voxel(indices[0]) : @"-", sum];
}

static NSString *describeVoxels(MDLVoxelArray *voxels) {
    MDLVoxelIndexExtent extent = voxels.voxelIndexExtent;
    return [NSString stringWithFormat:@"count %lu, extent %@..%@, box %@, signed %d", (unsigned long)voxels.count,
            voxel(extent.minimumExtent), voxel(extent.maximumExtent), aabb(voxels.boundingBox), voxels.isValidSignedShellField];
}

static NSString *describeVoxelMesh(MDLMesh *mesh) {
    if (!mesh) return @"nil";
    NSMutableArray *names = [NSMutableArray array];
    for (MDLVertexAttribute *attribute in mesh.vertexDescriptor.attributes) {
        if (attribute.format != MDLVertexFormatInvalid) {
            [names addObject:[NSString stringWithFormat:@"%@ %lx %lu %lu", attribute.name, (unsigned long)attribute.format,
                              (unsigned long)attribute.offset, (unsigned long)attribute.bufferIndex]];
        }
    }
    MDLSubmesh *submesh = mesh.submeshes.firstObject;
    return [NSString stringWithFormat:@"attributes %@; submesh %lu bits %lu geometry %ld, material %@", [names componentsJoinedByString:@", "],
            (unsigned long)mesh.submeshes.count, (unsigned long)submesh.indexType, (long)submesh.geometryType, submesh.material.name];
}

static void voxels(void) {
    say(@"== voxels");
    MDLMesh *cube = [MDLMesh newBoxWithDimensions:(vector_float3){1, 1, 1} segments:(vector_uint3){1, 1, 1}
                                     geometryType:MDLGeometryTypeTriangles inwardNormals:NO allocator:sharedAllocator()];
    MDLAsset *asset = [[MDLAsset alloc] initWithBufferAllocator:sharedAllocator()];
    [asset addObject:cube];
    MDLVoxelArray *voxels = [[MDLVoxelArray alloc] initWithAsset:asset divisions:4 patchRadius:0];
    say(@"box4: %@", describeVoxels(voxels));
    say(@"  indices %@", voxelList(voxels.voxelIndices));
    MDLVoxelIndexExtent corner = {{0, 0, 0, 0}, {1, 1, 1, 0}};
    say(@"  within %@", voxelList([voxels voxelsWithinExtent:corner]));
    MDLVoxelIndex first = ((const MDLVoxelIndex *)sortedVoxels(voxels.voxelIndices).bytes)[0];
    say(@"  first at %@, box %@", v3([voxels spatialLocationOfIndex:first]), aabb([voxels voxelBoundingBoxAtIndex:first]));
    say(@"  index of (0.1, 0.2, 0.3) %@, of (-0.5, -0.5, -0.5) %@", voxel([voxels indexOfSpatialLocation:(vector_float3){0.1, 0.2, 0.3}]),
        voxel([voxels indexOfSpatialLocation:(vector_float3){-0.5, -0.5, -0.5}]));
    say(@"  exists first %d, shell 3 %d, any shell %d, inside %d, any x %d", [voxels voxelExistsAtIndex:first allowAnyX:NO allowAnyY:NO allowAnyZ:NO allowAnyShell:NO],
        [voxels voxelExistsAtIndex:(MDLVoxelIndex){first.x, first.y, first.z, 3} allowAnyX:NO allowAnyY:NO allowAnyZ:NO allowAnyShell:NO],
        [voxels voxelExistsAtIndex:(MDLVoxelIndex){first.x, first.y, first.z, 3} allowAnyX:NO allowAnyY:NO allowAnyZ:NO allowAnyShell:YES],
        [voxels voxelExistsAtIndex:(MDLVoxelIndex){0, 0, 0, 0} allowAnyX:NO allowAnyY:NO allowAnyZ:NO allowAnyShell:NO],
        [voxels voxelExistsAtIndex:(MDLVoxelIndex){99, first.y, first.z, 0} allowAnyX:YES allowAnyY:NO allowAnyZ:NO allowAnyShell:NO]);
    MDLMesh *surface = [voxels meshUsingAllocator:sharedAllocator()];
    say(@"  mesh: vertices %lu, indices %lu, box %@", (unsigned long)surface.vertexCount, (unsigned long)surface.submeshes.firstObject.indexCount,
        aabb(surface.boundingBox));
    say(@"    %@", describeVoxelMesh(surface));
    say(@"  coarse: %@", describeVoxelMesh([voxels coarseMesh]));
    say(@"  thickness %@ %@", num(voxels.shellFieldInteriorThickness), num(voxels.shellFieldExteriorThickness));

    MDLVoxelIndex picked[3] = {{0, 0, 0, 0}, {1, 0, 0, 0}, {2, 3, 1, 0}};
    MDLVoxelArray *data = [[MDLVoxelArray alloc] initWithData:[NSData dataWithBytes:picked length:sizeof(picked)]
                                                 boundingBox:(MDLAxisAlignedBoundingBox){.maxBounds = {1, 1, 1}, .minBounds = {0, 0, 0}} voxelExtent:0.5];
    say(@"data: %@", describeVoxels(data));
    say(@"  at %@, index %@", v3([data spatialLocationOfIndex:picked[2]]), voxel([data indexOfSpatialLocation:(vector_float3){0.6, 0.1, 0.1}]));
    [data setVoxelAtIndex:(MDLVoxelIndex){5, 5, 5, 0}];
    [data setVoxelAtIndex:(MDLVoxelIndex){0, 0, 0, 2}];
    say(@"  set: %@, indices %@", describeVoxels(data), voxelList(data.voxelIndices));

    MDLVoxelArray *other = [[MDLVoxelArray alloc] initWithData:[NSData dataWithBytes:picked length:sizeof(MDLVoxelIndex) * 2]
                                                  boundingBox:(MDLAxisAlignedBoundingBox){.maxBounds = {1, 1, 1}, .minBounds = {0, 0, 0}} voxelExtent:0.5];
    [other setVoxelAtIndex:(MDLVoxelIndex){7, 7, 7, 0}];
    MDLVoxelArray *joined = [[MDLVoxelArray alloc] initWithData:data.voxelIndices boundingBox:(MDLAxisAlignedBoundingBox){.maxBounds = {1, 1, 1}, .minBounds = {0, 0, 0}} voxelExtent:0.5];
    [joined unionWithVoxels:other];
    say(@"union: %@", voxelList(joined.voxelIndices));
    [joined intersectWithVoxels:data];
    say(@"intersect: %@", voxelList(joined.voxelIndices));
    [joined differenceWithVoxels:other];
    say(@"difference: %@", voxelList(joined.voxelIndices));

    MDLVoxelArray *added = [[MDLVoxelArray alloc] initWithData:[NSData data] boundingBox:(MDLAxisAlignedBoundingBox){.maxBounds = {1, 1, 1}, .minBounds = {0, 0, 0}} voxelExtent:1];
    say(@"empty: %@", describeVoxels(added));
    [added setVoxelsForMesh:cube divisions:4 patchRadius:0];
    say(@"by mesh: %@", describeVoxels(added));
    [voxels convertToSignedShellField];
    // Model I/O also adds a shell inside and out of an array without shells, which SceneModel doesn't.
    say(@"converted: signed %d", voxels.isValidSignedShellField);
}

@interface SculptorIrradianceSource : NSObject <MDLLightProbeIrradianceDataSource>
@end

@implementation SculptorIrradianceSource
@synthesize boundingBox;
- (instancetype)init {
    if ((self = [super init])) boundingBox = (MDLAxisAlignedBoundingBox){.maxBounds = {1, 1, 0.5}, .minBounds = {-1, 0, 0}};
    return self;
}
- (NSUInteger)sphericalHarmonicsLevel { return 2; }
- (NSData *)sphericalHarmonicsCoefficientsAtPosition:(vector_float3)position {
    float values[27] = {position.x};
    return [NSData dataWithBytes:values length:sizeof(values)];
}
@end

static MDLTexture *cubeMap(int side, void (^texel)(int face, int x, int y, uint8_t *rgba)) {
    NSMutableData *data = [NSMutableData dataWithLength:side * side * 6 * 4];
    uint8_t *bytes = data.mutableBytes;
    for (int face = 0; face < 6; face++) for (int y = 0; y < side; y++) for (int x = 0; x < side; x++) {
        texel(face, x, y, bytes + ((face * side + y) * side + x) * 4);
    }
    return [[MDLTexture alloc] initWithData:data topLeftOrigin:YES name:@"cube" dimensions:(vector_int2){side, side * 6} rowStride:side * 4
                               channelCount:4 channelEncoding:MDLTextureChannelEncodingUInt8 isCube:YES];
}

static NSString *coefficients(NSData *data) {
    if (!data) return @"nil";
    const float *values = data.bytes;
    NSMutableArray *parts = [NSMutableArray array];
    for (NSUInteger i = 0; i < data.length / sizeof(float); i++) [parts addObject:total(values[i])];
    return [NSString stringWithFormat:@"%lu: %@", (unsigned long)parts.count, [parts componentsJoinedByString:@" "]];
}

static void probes(void) {
    say(@"== light probes");
    MDLLightProbe *bare = [[MDLLightProbe alloc] initWithReflectiveTexture:nil irradianceTexture:nil];
    say(@"bare: type %lu, level %lu, coefficients %@", (unsigned long)bare.lightType, (unsigned long)bare.sphericalHarmonicsLevel,
        coefficients(bare.sphericalHarmonicsCoefficients));
    [bare generateSphericalHarmonicsFromIrradiance:2];
    say(@"  generated: level %lu, coefficients %@", (unsigned long)bare.sphericalHarmonicsLevel, coefficients(bare.sphericalHarmonicsCoefficients));
    MDLTexture *constant = cubeMap(8, ^(int face, int x, int y, uint8_t *rgba) { rgba[0] = 255; rgba[1] = 128; rgba[2] = 64; rgba[3] = 255; });
    for (NSUInteger level = 0; level <= 3; level++) {
        MDLLightProbe *probe = [[MDLLightProbe alloc] initWithReflectiveTexture:nil irradianceTexture:constant];
        [probe generateSphericalHarmonicsFromIrradiance:level];
        say(@"constant %lu: level %lu, %@, same texture %d", (unsigned long)level, (unsigned long)probe.sphericalHarmonicsLevel,
            coefficients(probe.sphericalHarmonicsCoefficients), probe.irradianceTexture == constant);
    }
    MDLLightProbe *lit = [[MDLLightProbe alloc] initWithReflectiveTexture:nil irradianceTexture:cubeMap(8, ^(int face, int x, int y, uint8_t *rgba) {
        uint8_t value = face == 2 ? 255 : 0;
        rgba[0] = value; rgba[1] = value; rgba[2] = value; rgba[3] = 255;
    })];
    [lit generateSphericalHarmonicsFromIrradiance:1];
    say(@"top lit: %@", coefficients(lit.sphericalHarmonicsCoefficients));

    MDLLightProbe *made = [MDLLightProbe lightProbeWithTextureSize:8 forLocation:[[MDLTransform alloc] init] lightsToConsider:@[]
                                                objectsToConsider:@[] reflectiveCubemap:constant irradianceCubemap:nil];
    const float *madeValues = made.sphericalHarmonicsCoefficients.bytes;
    say(@"made: %@, type %lu, level %lu, %lu coefficients, red %.2f, same reflective %d", NSStringFromClass(made.class),
        (unsigned long)made.lightType, (unsigned long)made.sphericalHarmonicsLevel,
        (unsigned long)(made.sphericalHarmonicsCoefficients.length / sizeof(float)), madeValues ? madeValues[0] : 0.0f,
        made.reflectiveTexture == constant);
    say(@"  reflective %@", describeTexture(made.reflectiveTexture));
    say(@"  irradiance %@", describeTexture(made.irradianceTexture));

    NSArray<MDLLightProbe *> *placed = [MDLAsset placeLightProbesWithDensity:1 heuristic:MDLProbePlacementUniformGrid
                                                  usingIrradianceDataSource:[[SculptorIrradianceSource alloc] init]];
    NSMutableArray *positions = [NSMutableArray array];
    for (MDLLightProbe *probe in placed) {
        [positions addObject:v3(((MDLTransform *)probe.transform).translation)];
    }
    say(@"placed %lu: %@, level %lu", (unsigned long)placed.count, [positions componentsJoinedByString:@" "],
        (unsigned long)placed.firstObject.sphericalHarmonicsLevel);

    say(@"== photometric lights");
    NSURL *ies = writeFile(@"sculptor-spot.ies", @"IESNA:LM-63-2002\n[TEST] sculptor\n[MANUFAC] none\nTILT=NONE\n1 1000 1 7 3 1 1 0 0 0\n1 1 50\n"
                                                 @"0 10 20 30 40 60 90\n0 90 180\n1000 900 600 100 0 0 0\n1000 950 700 300 50 0 0\n"
                                                 @"1000 900 600 100 0 0 0\n");
    MDLPhotometricLight *spot = [[MDLPhotometricLight alloc] initWithIESProfile:ies];
    say(@"spot: %@ type %lu, lumens %.0f, cone %@ %@, attenuation %@ %@", NSStringFromClass(spot.class), (unsigned long)spot.lightType,
        spot.lumens, num(spot.innerConeAngle), num(spot.outerConeAngle), num(spot.attenuationStartDistance), num(spot.attenuationEndDistance));
    // SceneModel's default 6500 K color is within a hundredth of Model I/O's; a color of its own is the same.
    CGColorRef warm = CGColorCreateSRGB(1, 0.5, 0.25, 1);
    spot.color = warm;
    CGColorRelease(warm);
    const CGFloat *set = CGColorGetComponents(spot.color);
    say(@"  color %zu components %.2f %.2f %.2f %.2f", CGColorGetNumberOfComponents(spot.color), set[0], set[1], set[2], set[3]);
    for (int i = 0; i < 3; i++) {
        vector_float3 point = (vector_float3[]){{0, 0, -3}, {1, 0, -3}, {0, 0, 3}}[i];
        CGColorRef irradiance = [spot irradianceAtPoint:point];
        const CGFloat *c = CGColorGetComponents(irradiance);
        say(@"  irradiance at %@: %zu components %.2f %.2f %.2f %.2f", v3(point), CGColorGetNumberOfComponents(irradiance), c[0], c[1], c[2], c[3]);
    }
    say(@"  cube map before %@", spot.lightCubeMap ? @"some" : @"none");
    [spot generateCubemapFromLight:8];
    say(@"  cube map %@", describeTexture(spot.lightCubeMap));
    [spot generateSphericalHarmonicsFromLight:2];
    say(@"  harmonics level %lu, %@", (unsigned long)spot.sphericalHarmonicsLevel, coefficients(spot.sphericalHarmonicsCoefficients));
    say(@"  texture %@", describeTexture([spot generateTexture:16]));
    say(@"missing: %@", [[MDLPhotometricLight alloc] initWithIESProfile:[NSURL fileURLWithPath:@"/nonexistent/missing.ies"]] ? @"some" : @"nil");
}

int main(void) {
    @autoreleasepool {
        vertexDescriptors();
        buffers();
        generators();
        operations();
        submeshes();
        materials();
        transforms();
        transformStacks();
        textures();
        resolvers();
        skeletons();
        voxels();
        probes();
        objects();
        assets();
        say(@"done");
    }
    return 0;
}
