import CPerryGeometry
import Glibc
import PerryObjCInterop

// GLKit's math that is not inline in its headers: inverses, projection,
// quaternion angles, axes and interpolation, and the string forms. Matrices
// are column-major: m[column * size + row].

enum GLKMath {
    static let identity4 = GLKMatrix4(m: (1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1))
    static let identity3 = GLKMatrix3(m: (1, 0, 0, 0, 1, 0, 0, 0, 1))

    static func array(_ m: GLKMatrix4) -> [Float] { withUnsafeBytes(of: m.m) { Array($0.bindMemory(to: Float.self)) } }
    static func array(_ m: GLKMatrix3) -> [Float] { withUnsafeBytes(of: m.m) { Array($0.bindMemory(to: Float.self)) } }

    static func matrix4(_ a: [Float]) -> GLKMatrix4 {
        var m = GLKMatrix4()
        withUnsafeMutableBytes(of: &m.m) { $0.bindMemory(to: Float.self).update(from: a) }
        return m
    }

    static func matrix3(_ a: [Float]) -> GLKMatrix3 {
        var m = GLKMatrix3()
        withUnsafeMutableBytes(of: &m.m) { $0.bindMemory(to: Float.self).update(from: a) }
        return m
    }

    /// The inverse of a 4 by 4 matrix by cofactors; nil when singular.
    static func invert4(_ m: [Float]) -> [Float]? {
        var inv = [Float](repeating: 0, count: 16)
        inv[0] = m[5] * m[10] * m[15] - m[5] * m[11] * m[14] - m[9] * m[6] * m[15] + m[9] * m[7] * m[14] + m[13] * m[6] * m[11] - m[13] * m[7] * m[10]
        inv[4] = -m[4] * m[10] * m[15] + m[4] * m[11] * m[14] + m[8] * m[6] * m[15] - m[8] * m[7] * m[14] - m[12] * m[6] * m[11] + m[12] * m[7] * m[10]
        inv[8] = m[4] * m[9] * m[15] - m[4] * m[11] * m[13] - m[8] * m[5] * m[15] + m[8] * m[7] * m[13] + m[12] * m[5] * m[11] - m[12] * m[7] * m[9]
        inv[12] = -m[4] * m[9] * m[14] + m[4] * m[10] * m[13] + m[8] * m[5] * m[14] - m[8] * m[6] * m[13] - m[12] * m[5] * m[10] + m[12] * m[6] * m[9]
        inv[1] = -m[1] * m[10] * m[15] + m[1] * m[11] * m[14] + m[9] * m[2] * m[15] - m[9] * m[3] * m[14] - m[13] * m[2] * m[11] + m[13] * m[3] * m[10]
        inv[5] = m[0] * m[10] * m[15] - m[0] * m[11] * m[14] - m[8] * m[2] * m[15] + m[8] * m[3] * m[14] + m[12] * m[2] * m[11] - m[12] * m[3] * m[10]
        inv[9] = -m[0] * m[9] * m[15] + m[0] * m[11] * m[13] + m[8] * m[1] * m[15] - m[8] * m[3] * m[13] - m[12] * m[1] * m[11] + m[12] * m[3] * m[9]
        inv[13] = m[0] * m[9] * m[14] - m[0] * m[10] * m[13] - m[8] * m[1] * m[14] + m[8] * m[2] * m[13] + m[12] * m[1] * m[10] - m[12] * m[2] * m[9]
        inv[2] = m[1] * m[6] * m[15] - m[1] * m[7] * m[14] - m[5] * m[2] * m[15] + m[5] * m[3] * m[14] + m[13] * m[2] * m[7] - m[13] * m[3] * m[6]
        inv[6] = -m[0] * m[6] * m[15] + m[0] * m[7] * m[14] + m[4] * m[2] * m[15] - m[4] * m[3] * m[14] - m[12] * m[2] * m[7] + m[12] * m[3] * m[6]
        inv[10] = m[0] * m[5] * m[15] - m[0] * m[7] * m[13] - m[4] * m[1] * m[15] + m[4] * m[3] * m[13] + m[12] * m[1] * m[7] - m[12] * m[3] * m[5]
        inv[14] = -m[0] * m[5] * m[14] + m[0] * m[6] * m[13] + m[4] * m[1] * m[14] - m[4] * m[2] * m[13] - m[12] * m[1] * m[6] + m[12] * m[2] * m[5]
        inv[3] = -m[1] * m[6] * m[11] + m[1] * m[7] * m[10] + m[5] * m[2] * m[11] - m[5] * m[3] * m[10] - m[9] * m[2] * m[7] + m[9] * m[3] * m[6]
        inv[7] = m[0] * m[6] * m[11] - m[0] * m[7] * m[10] - m[4] * m[2] * m[11] + m[4] * m[3] * m[10] + m[8] * m[2] * m[7] - m[8] * m[3] * m[6]
        inv[11] = -m[0] * m[5] * m[11] + m[0] * m[7] * m[9] + m[4] * m[1] * m[11] - m[4] * m[3] * m[9] - m[8] * m[1] * m[7] + m[8] * m[3] * m[5]
        inv[15] = m[0] * m[5] * m[10] - m[0] * m[6] * m[9] - m[4] * m[1] * m[10] + m[4] * m[2] * m[9] + m[8] * m[1] * m[6] - m[8] * m[2] * m[5]
        let determinant = m[0] * inv[0] + m[1] * inv[4] + m[2] * inv[8] + m[3] * inv[12]
        guard determinant != 0 else { return nil }
        return inv.map { $0 / determinant }
    }

    static func invert3(_ m: [Float]) -> [Float]? {
        let a = m[0], b = m[3], c = m[6], d = m[1], e = m[4], f = m[7], g = m[2], h = m[5], i = m[8]
        let determinant = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g)
        guard determinant != 0 else { return nil }
        // Row-major cofactors, written back column-major.
        let rows: [Float] = [e * i - f * h, c * h - b * i, b * f - c * e,
                             f * g - d * i, a * i - c * g, c * d - a * f,
                             d * h - e * g, b * g - a * h, a * e - b * d]
        return [rows[0], rows[3], rows[6], rows[1], rows[4], rows[7], rows[2], rows[5], rows[8]].map { $0 / determinant }
    }

    static func transpose(_ m: [Float], _ n: Int) -> [Float] {
        (0..<n * n).map { index in m[(index % n) * n + index / n] }
    }

    /// A number as GLKit's strings print it: %g.
    static func format(_ value: Float) -> String {
        var buffer = [CChar](repeating: 0, count: 32)
        _ = withVaList([Double(value)]) { vsnprintf(&buffer, buffer.count, "%g", $0) }
        return String(cString: buffer)
    }

    static func describe(_ values: [Float]) -> String { "{" + values.map(format).joined(separator: ", ") + "}" }

    static func describe(columns values: [Float], _ n: Int) -> String {
        "{" + (0..<n).map { column in describe(Array(values[column * n..<(column + 1) * n])) }.joined(separator: ", ") + "}"
    }
}


enum Quaternions {
    /// From a rotation matrix by rows, as Shepperd's method.
    static func make(m00: Float, m01: Float, m02: Float, m10: Float, m11: Float, m12: Float, m20: Float, m21: Float, m22: Float)
        -> GLKQuaternion {
        let trace = m00 + m11 + m22
        if trace > 0 {
            let s = (trace + 1).squareRoot() * 2
            return GLKQuaternion(q: ((m21 - m12) / s, (m02 - m20) / s, (m10 - m01) / s, s / 4))
        } else if m00 > m11, m00 > m22 {
            let s = (1 + m00 - m11 - m22).squareRoot() * 2
            return GLKQuaternion(q: (s / 4, (m01 + m10) / s, (m02 + m20) / s, (m21 - m12) / s))
        } else if m11 > m22 {
            let s = (1 + m11 - m00 - m22).squareRoot() * 2
            return GLKQuaternion(q: ((m01 + m10) / s, s / 4, (m12 + m21) / s, (m02 - m20) / s))
        } else {
            let s = (1 + m22 - m00 - m11).squareRoot() * 2
            return GLKQuaternion(q: ((m02 + m20) / s, (m12 + m21) / s, s / 4, (m10 - m01) / s))
        }
    }

    static func rotate(_ q: GLKQuaternion, _ v: (Float, Float, Float)) -> (Float, Float, Float) {
        let (x, y, z, w) = q.q
        // v + 2w(q × v) + 2 q × (q × v)
        let t = (2 * (y * v.2 - z * v.1), 2 * (z * v.0 - x * v.2), 2 * (x * v.1 - y * v.0))
        return (v.0 + w * t.0 + (y * t.2 - z * t.1), v.1 + w * t.1 + (z * t.0 - x * t.2), v.2 + w * t.2 + (x * t.1 - y * t.0))
    }
}
