import CPerryGeometry
import PerryObjCInterop

// CIDetector: detectors of faces, rectangles, QR codes and text, as Core
// Image makes them, of the type asked for, and none of a type it doesn't
// know. There is no recognizer of any of these here, so a detector finds
// nothing in any image: an empty array of features, as macOS gives for an
// image with none.

private let detectorTypes: Set<String> = ["CIDetectorTypeFace", "CIDetectorTypeRectangle", "CIDetectorTypeQRCode", "CIDetectorTypeText"]

@ObjCClass("CIDetector")
open class CIDetector: NSObject {
    var type = ""

    @ObjCMethod("init")
    public required override init() { super.init() }

    /// A detector of the type; nil, with Core Image's complaint, of a type
    /// it doesn't know.
    @ObjCClassMethod("detectorOfType:context:options:")
    static func detector(_ cls: ObjCClass, type: String?, context: NSObject?, options: NSObject?) -> NSObject? {
        guard let type, detectorTypes.contains(type) else {
            quartzWarning("[CIDetector detectorOfType:context:options:] failed because type \(type ?? "(null)") is unknown.")
            return nil
        }
        let detector = CIDetector()
        detector.type = type
        return detector
    }

    @ObjCMethod("featuresInImage:") func features(in image: NSObject?) -> NSObject { NSMutableArray.empty() }
    @ObjCMethod("featuresInImage:options:") func features(in image: NSObject?, options: NSObject?) -> NSObject { NSMutableArray.empty() }
}

/// A feature a detector found: none are, so none is made.
@ObjCClass("CIFeature")
open class CIFeature: NSObject {
    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("type") func featureType() -> String { "" }
    @ObjCMethod("bounds") func bounds() -> CGRect { CGRect(origin: CGPoint(x: 0, y: 0), size: CGSize(width: 0, height: 0)) }
}

@ObjCConstants
enum DetectorKeys {
    static let CIDetectorTypeFace = "CIDetectorTypeFace"
    static let CIDetectorTypeRectangle = "CIDetectorTypeRectangle"
    static let CIDetectorTypeQRCode = "CIDetectorTypeQRCode"
    static let CIDetectorTypeText = "CIDetectorTypeText"
    static let CIDetectorAccuracy = "CIDetectorAccuracy"
    static let CIDetectorAccuracyLow = "CIDetectorAccuracyLow"
    static let CIDetectorAccuracyHigh = "CIDetectorAccuracyHigh"
    static let CIDetectorTracking = "CIDetectorTracking"
    static let CIDetectorMinFeatureSize = "CIDetectorMinFeatureSize"
    static let CIDetectorMaxFeatureCount = "CIDetectorMaxFeatureCount"
    static let CIDetectorNumberOfAngles = "CIDetectorNumberOfAngles"
    static let CIDetectorImageOrientation = "CIDetectorImageOrientation"
    static let CIDetectorEyeBlink = "CIDetectorEyeBlink"
    static let CIDetectorSmile = "CIDetectorSmile"
    static let CIDetectorFocalLength = "CIDetectorFocalLength"
    static let CIDetectorAspectRatio = "CIDetectorAspectRatio"
    static let CIDetectorReturnSubFeatures = "CIDetectorReturnSubFeatures"
    static let CIFeatureTypeFace = "Face"
    static let CIFeatureTypeRectangle = "Rectangle"
    static let CIFeatureTypeQRCode = "QRCode"
    static let CIFeatureTypeText = "Text"
}
