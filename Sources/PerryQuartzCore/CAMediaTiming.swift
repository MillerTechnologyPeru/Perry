import PerryObjCInterop

@ObjCProtocol("CAMediaTiming")
protocol CAMediaTimingProtocol {
    @ObjCRequired("beginTime") func beginTime() -> Double
    @ObjCRequired("setBeginTime:") func setBeginTime(_ value: Double)
    @ObjCRequired("duration") func duration() -> Double
    @ObjCRequired("setDuration:") func setDuration(_ value: Double)
    @ObjCRequired("speed") func speed() -> Float
    @ObjCRequired("setSpeed:") func setSpeed(_ value: Float)
    @ObjCRequired("timeOffset") func timeOffset() -> Double
    @ObjCRequired("setTimeOffset:") func setTimeOffset(_ value: Double)
    @ObjCRequired("repeatCount") func repeatCount() -> Float
    @ObjCRequired("setRepeatCount:") func setRepeatCount(_ value: Float)
    @ObjCRequired("repeatDuration") func repeatDuration() -> Double
    @ObjCRequired("setRepeatDuration:") func setRepeatDuration(_ value: Double)
    @ObjCRequired("autoreverses") func autoreverses() -> Bool
    @ObjCRequired("setAutoreverses:") func setAutoreverses(_ value: Bool)
    @ObjCRequired("fillMode") func fillMode() -> String
    @ObjCRequired("setFillMode:") func setFillMode(_ value: String?)
}
