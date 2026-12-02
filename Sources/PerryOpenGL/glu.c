// GLU, which OpenGL.framework has with its own functions and Linux has in a
// separate library (libGLU) that a system need not have: the camera and
// projection helpers, gluProject and gluUnProject, quadrics, and mipmaps,
// over libGL's own functions. Chess draws its board and pieces with them.

#include "PerryOpenGL.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

enum {
    GL_TRIANGLE_FAN = 0x0006, GL_QUAD_STRIP = 0x0008, GL_TEXTURE_2D = 0x0DE1, GL_TRUE = 1,
    GL_GENERATE_MIPMAP = 0x8191,
    GLU_SMOOTH = 100000, GLU_FLAT = 100001, GLU_NONE = 100002,
    GLU_OUTSIDE = 100020, GLU_INSIDE = 100021,
};

#define GLU_EXPORT(name) __attribute__((visibility("default"), used)) __asm__("_" #name)

// A function some of whose arguments come after a double, or past f8. On
// 32-bit PowerPC, Darwin's caller leaves the general registers a double
// would have taken unset and goes on in the next ones, where Linux's callee
// doesn't look: there it is exported as perry_ppc_moved_<name>, with its
// type encoding from perry_ppc_types_<name>, and the loader moves Darwin's
// arguments to where Linux's ABI has them (ppc_abi.c). Elsewhere it is
// exported as it is.
#if defined(__powerpc__) && !defined(__powerpc64__)
#define GLU_MOVED_EXPORT(name, types) \
    __attribute__((visibility("default"), used)) __asm__("perry_ppc_moved_" #name); \
    __attribute__((visibility("default"), used)) const char *perry_ppc_types_##name(void); \
    const char *perry_ppc_types_##name(void) { return types; }
#else
#define GLU_MOVED_EXPORT(name, types) GLU_EXPORT(name);
#endif

// libGL's functions, looked up once each.
#define GL_FUNCTION(type, name, arguments) \
    static type (*name##_function) arguments; \
    if (!name##_function) name##_function = (type (*) arguments)perry_opengl_function("_" #name)

static void multiply(const double m[16]) {
    GL_FUNCTION(void, glMultMatrixd, (const double *));
    if (glMultMatrixd_function) glMultMatrixd_function(m);
}

// MARK: - Projection and camera

void perry_gluPerspective(double fovy, double aspect, double near, double far) GLU_EXPORT(gluPerspective);
void perry_gluPerspective(double fovy, double aspect, double near, double far) {
    double radians = fovy / 2 * M_PI / 180, depth = far - near, sine = sin(radians);
    if (depth == 0 || sine == 0 || aspect == 0) return;
    double cotangent = cos(radians) / sine;
    double m[16] = {0};
    m[0] = cotangent / aspect;
    m[5] = cotangent;
    m[10] = -(far + near) / depth;
    m[11] = -1;
    m[14] = -2 * near * far / depth;
    multiply(m);
}

void perry_gluOrtho2D(double left, double right, double bottom, double top) GLU_EXPORT(gluOrtho2D);
void perry_gluOrtho2D(double left, double right, double bottom, double top) {
    GL_FUNCTION(void, glOrtho, (double, double, double, double, double, double));
    if (glOrtho_function) glOrtho_function(left, right, bottom, top, -1, 1);
}

static void normalize(double v[3]) {
    double length = sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]);
    if (length == 0) return;
    v[0] /= length, v[1] /= length, v[2] /= length;
}

static void cross(const double a[3], const double b[3], double out[3]) {
    out[0] = a[1] * b[2] - a[2] * b[1];
    out[1] = a[2] * b[0] - a[0] * b[2];
    out[2] = a[0] * b[1] - a[1] * b[0];
}

void perry_gluLookAt(double eyeX, double eyeY, double eyeZ, double centerX, double centerY, double centerZ,
                     double upX, double upY, double upZ) GLU_MOVED_EXPORT(gluLookAt, "vddddddddd")
void perry_gluLookAt(double eyeX, double eyeY, double eyeZ, double centerX, double centerY, double centerZ,
                     double upX, double upY, double upZ) {
    double forward[3] = {centerX - eyeX, centerY - eyeY, centerZ - eyeZ}, up[3] = {upX, upY, upZ}, side[3];
    normalize(forward);
    cross(forward, up, side);
    normalize(side);
    cross(side, forward, up);
    double m[16] = {
        side[0], up[0], -forward[0], 0,
        side[1], up[1], -forward[1], 0,
        side[2], up[2], -forward[2], 0,
        0, 0, 0, 1,
    };
    multiply(m);
    GL_FUNCTION(void, glTranslated, (double, double, double));
    if (glTranslated_function) glTranslated_function(-eyeX, -eyeY, -eyeZ);
}

// MARK: - Projecting points

/// m × v, for column-major m.
static void transform(const double m[16], const double in[4], double out[4]) {
    for (int row = 0; row < 4; row++)
        out[row] = in[0] * m[row] + in[1] * m[4 + row] + in[2] * m[8 + row] + in[3] * m[12 + row];
}

/// a × b, column-major.
static void product(const double a[16], const double b[16], double out[16]) {
    for (int column = 0; column < 4; column++)
        for (int row = 0; row < 4; row++)
            out[column * 4 + row] = a[row] * b[column * 4] + a[4 + row] * b[column * 4 + 1]
                                  + a[8 + row] * b[column * 4 + 2] + a[12 + row] * b[column * 4 + 3];
}

/// The inverse of m, by Gauss-Jordan elimination; false for a singular m.
static int invert(const double m[16], double out[16]) {
    double work[4][8];
    for (int row = 0; row < 4; row++)
        for (int column = 0; column < 4; column++) {
            work[row][column] = m[column * 4 + row];
            work[row][column + 4] = row == column;
        }
    for (int column = 0; column < 4; column++) {
        int pivot = column;
        for (int row = column + 1; row < 4; row++)
            if (fabs(work[row][column]) > fabs(work[pivot][column])) pivot = row;
        if (work[pivot][column] == 0) return 0;
        if (pivot != column)
            for (int k = 0; k < 8; k++) {
                double swap = work[column][k];
                work[column][k] = work[pivot][k];
                work[pivot][k] = swap;
            }
        double scale = work[column][column];
        for (int k = 0; k < 8; k++) work[column][k] /= scale;
        for (int row = 0; row < 4; row++) {
            if (row == column) continue;
            double factor = work[row][column];
            for (int k = 0; k < 8; k++) work[row][k] -= factor * work[column][k];
        }
    }
    for (int row = 0; row < 4; row++)
        for (int column = 0; column < 4; column++) out[column * 4 + row] = work[row][column + 4];
    return 1;
}

int perry_gluProject(double objX, double objY, double objZ, const double *model, const double *projection,
                     const int *viewport, double *winX, double *winY, double *winZ) GLU_MOVED_EXPORT(gluProject, "iddd^d^d^i^d^d^d")
int perry_gluProject(double objX, double objY, double objZ, const double *model, const double *projection,
                     const int *viewport, double *winX, double *winY, double *winZ) {
    double in[4] = {objX, objY, objZ, 1}, eye[4], clip[4];
    transform(model, in, eye);
    transform(projection, eye, clip);
    if (clip[3] == 0) return 0;
    for (int i = 0; i < 3; i++) clip[i] = clip[i] / clip[3] * 0.5 + 0.5;
    *winX = viewport[0] + clip[0] * viewport[2];
    *winY = viewport[1] + clip[1] * viewport[3];
    *winZ = clip[2];
    return 1;
}

int perry_gluUnProject(double winX, double winY, double winZ, const double *model, const double *projection,
                       const int *viewport, double *objX, double *objY, double *objZ) GLU_MOVED_EXPORT(gluUnProject, "iddd^d^d^i^d^d^d")
int perry_gluUnProject(double winX, double winY, double winZ, const double *model, const double *projection,
                       const int *viewport, double *objX, double *objY, double *objZ) {
    double both[16], inverse[16];
    product(projection, model, both);
    if (!invert(both, inverse) || viewport[2] == 0 || viewport[3] == 0) return 0;
    double in[4] = {
        (winX - viewport[0]) / viewport[2] * 2 - 1,
        (winY - viewport[1]) / viewport[3] * 2 - 1,
        winZ * 2 - 1, 1,
    }, out[4];
    transform(inverse, in, out);
    if (out[3] == 0) return 0;
    *objX = out[0] / out[3];
    *objY = out[1] / out[3];
    *objZ = out[2] / out[3];
    return 1;
}

// MARK: - Quadrics

typedef struct quadric {
    int normals, orientation, texture;
} quadric;

quadric *perry_gluNewQuadric(void) GLU_EXPORT(gluNewQuadric);
quadric *perry_gluNewQuadric(void) {
    quadric *q = malloc(sizeof *q);
    if (q) *q = (quadric){.normals = GLU_SMOOTH, .orientation = GLU_OUTSIDE, .texture = 0};
    return q;
}

void perry_gluDeleteQuadric(quadric *q) GLU_EXPORT(gluDeleteQuadric);
void perry_gluDeleteQuadric(quadric *q) { free(q); }

void perry_gluQuadricNormals(quadric *q, unsigned normals) GLU_EXPORT(gluQuadricNormals);
void perry_gluQuadricNormals(quadric *q, unsigned normals) { if (q) q->normals = (int)normals; }

void perry_gluQuadricOrientation(quadric *q, unsigned orientation) GLU_EXPORT(gluQuadricOrientation);
void perry_gluQuadricOrientation(quadric *q, unsigned orientation) { if (q) q->orientation = (int)orientation; }

void perry_gluQuadricTexture(quadric *q, unsigned char texture) GLU_EXPORT(gluQuadricTexture);
void perry_gluQuadricTexture(quadric *q, unsigned char texture) { if (q) q->texture = texture; }

typedef struct immediate {
    void (*begin)(unsigned);
    void (*end)(void);
    void (*normal)(float, float, float);
    void (*texcoord)(float, float);
    void (*vertex)(float, float, float);
} immediate;

static immediate gl_immediate(void) {
    GL_FUNCTION(void, glBegin, (unsigned));
    GL_FUNCTION(void, glEnd, (void));
    GL_FUNCTION(void, glNormal3f, (float, float, float));
    GL_FUNCTION(void, glTexCoord2f, (float, float));
    GL_FUNCTION(void, glVertex3f, (float, float, float));
    return (immediate){glBegin_function, glEnd_function, glNormal3f_function, glTexCoord2f_function, glVertex3f_function};
}

/// A cylinder (a cone if the radii differ) around z, from 0 to height.
void perry_gluCylinder(quadric *q, double base, double top, double height, int slices, int stacks) GLU_MOVED_EXPORT(gluCylinder, "v^vdddii")
void perry_gluCylinder(quadric *q, double base, double top, double height, int slices, int stacks) {
    immediate gl = gl_immediate();
    if (!q || !gl.begin || !gl.end || !gl.vertex || slices < 1 || stacks < 1) return;
    double sign = q->orientation == GLU_INSIDE ? -1 : 1;
    // The slope of the side, for its normals.
    double length = sqrt((base - top) * (base - top) + height * height);
    double nz = length == 0 ? 0 : (base - top) / length, nxy = length == 0 ? 1 : height / length;
    for (int stack = 0; stack < stacks; stack++) {
        double z0 = height * stack / stacks, z1 = height * (stack + 1) / stacks;
        double r0 = base + (top - base) * stack / stacks, r1 = base + (top - base) * (stack + 1) / stacks;
        gl.begin(GL_QUAD_STRIP);
        for (int slice = 0; slice <= slices; slice++) {
            // Inside, the strip runs the other way, so its faces turn inward.
            int at = q->orientation == GLU_INSIDE ? slices - slice : slice;
            double angle = 2 * M_PI * (at == slices ? 0 : at) / slices, x = sin(angle), y = cos(angle);
            if (q->normals != GLU_NONE && gl.normal)
                gl.normal((float)(sign * x * nxy), (float)(sign * y * nxy), (float)(sign * nz));
            if (q->texture && gl.texcoord) gl.texcoord((float)at / slices, (float)stack / stacks);
            gl.vertex((float)(r0 * x), (float)(r0 * y), (float)z0);
            if (q->texture && gl.texcoord) gl.texcoord((float)at / slices, (float)(stack + 1) / stacks);
            gl.vertex((float)(r1 * x), (float)(r1 * y), (float)z1);
        }
        gl.end();
    }
}

/// Part of a disk in the z = 0 plane: from start degrees (0 at +y, clockwise
/// toward +x) through sweep degrees, between the two radii.
void perry_gluPartialDisk(quadric *q, double inner, double outer, int slices, int loops, double start, double sweep)
    GLU_MOVED_EXPORT(gluPartialDisk, "v^vddiidd")
void perry_gluPartialDisk(quadric *q, double inner, double outer, int slices, int loops, double start, double sweep) {
    immediate gl = gl_immediate();
    if (!q || !gl.begin || !gl.end || !gl.vertex || slices < 1 || loops < 1 || outer <= 0) return;
    if (sweep < -360) sweep = -360;
    if (sweep > 360) sweep = 360;
    if (sweep < 0) start += sweep, sweep = -sweep;
    double sign = q->orientation == GLU_INSIDE ? -1 : 1;
    if (q->normals != GLU_NONE && gl.normal) gl.normal(0, 0, (float)sign);
    double first = start * M_PI / 180, span = sweep * M_PI / 180;
    for (int loop = 0; loop < loops; loop++) {
        double r0 = inner + (outer - inner) * loop / loops, r1 = inner + (outer - inner) * (loop + 1) / loops;
        gl.begin(GL_QUAD_STRIP);
        for (int slice = 0; slice <= slices; slice++) {
            int at = q->orientation == GLU_INSIDE ? slices - slice : slice;
            double angle = first + span * at / slices, x = sin(angle), y = cos(angle);
            // Outside faces +z: the strip's pairs go outer, then inner.
            if (q->texture && gl.texcoord) gl.texcoord((float)(0.5 + r1 / outer / 2 * x), (float)(0.5 + r1 / outer / 2 * y));
            gl.vertex((float)(r1 * x), (float)(r1 * y), 0);
            if (q->texture && gl.texcoord) gl.texcoord((float)(0.5 + r0 / outer / 2 * x), (float)(0.5 + r0 / outer / 2 * y));
            gl.vertex((float)(r0 * x), (float)(r0 * y), 0);
        }
        gl.end();
    }
}

void perry_gluDisk(quadric *q, double inner, double outer, int slices, int loops) GLU_MOVED_EXPORT(gluDisk, "v^vddii")
void perry_gluDisk(quadric *q, double inner, double outer, int slices, int loops) {
    perry_gluPartialDisk(q, inner, outer, slices, loops, 0, 360);
}

/// A sphere around the origin, in stacks from +z to -z.
void perry_gluSphere(quadric *q, double radius, int slices, int stacks) GLU_MOVED_EXPORT(gluSphere, "v^vdii")
void perry_gluSphere(quadric *q, double radius, int slices, int stacks) {
    immediate gl = gl_immediate();
    if (!q || !gl.begin || !gl.end || !gl.vertex || slices < 1 || stacks < 1) return;
    double sign = q->orientation == GLU_INSIDE ? -1 : 1;
    for (int stack = 0; stack < stacks; stack++) {
        double phi0 = M_PI * stack / stacks, phi1 = M_PI * (stack + 1) / stacks;
        gl.begin(GL_QUAD_STRIP);
        for (int slice = 0; slice <= slices; slice++) {
            int at = q->orientation == GLU_INSIDE ? slices - slice : slice;
            double theta = 2 * M_PI * (at == slices ? 0 : at) / slices, x = sin(theta), y = cos(theta);
            double phis[2] = {phi1, phi0};
            for (int k = 0; k < 2; k++) {
                double nx = x * sin(phis[k]), ny = y * sin(phis[k]), nz = cos(phis[k]);
                if (q->normals != GLU_NONE && gl.normal) gl.normal((float)(sign * nx), (float)(sign * ny), (float)(sign * nz));
                if (q->texture && gl.texcoord) gl.texcoord((float)at / slices, (float)(1 - phis[k] / M_PI));
                gl.vertex((float)(radius * nx), (float)(radius * ny), (float)(radius * nz));
            }
        }
        gl.end();
    }
}

// MARK: - Mipmaps

/// The image as level 0, with the driver making the smaller levels
/// (GL_GENERATE_MIPMAP, OpenGL 1.4). Any size is taken as it is: drivers of
/// OpenGL 2 and later take sizes that aren't powers of two.
int perry_gluBuild2DMipmaps(unsigned target, int components, int width, int height, unsigned format, unsigned type,
                            const void *data) GLU_EXPORT(gluBuild2DMipmaps);
int perry_gluBuild2DMipmaps(unsigned target, int components, int width, int height, unsigned format, unsigned type,
                            const void *data) {
    GL_FUNCTION(void, glTexParameteri, (unsigned, unsigned, int));
    GL_FUNCTION(void, glTexImage2D, (unsigned, int, int, int, int, int, unsigned, unsigned, const void *));
    if (!glTexImage2D_function) return 1;
    if (width < 1 || height < 1) return 100901;    // GLU_INVALID_VALUE
    if (glTexParameteri_function) glTexParameteri_function(target, GL_GENERATE_MIPMAP, GL_TRUE);
    glTexImage2D_function(target, 0, components, width, height, 0, format, type, data);
    return 0;
}
