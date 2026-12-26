/// 音量滑杆和真正输出的换算。人耳对响度的感觉不是线性的，平方以后滑杆每一段的变化才差不多大。
public enum VolumeCurve {
    public static func output(forSlider slider: Double) -> Double { slider * slider }
    public static func slider(forOutput output: Double) -> Double { (min(1, max(0, output)).squareRoot() * 100).rounded() / 100 }
}
