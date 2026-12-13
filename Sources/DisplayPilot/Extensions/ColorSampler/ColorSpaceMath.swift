import Foundation

enum ColorSpaceMath {
    static func sRGBToLinear(_ value: Double) -> Double {
        value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }

    static func linearToSRGB(_ value: Double) -> Double {
        value <= 0.0031308 ? 12.92 * value : 1.055 * pow(value, 1 / 2.4) - 0.055
    }

    static func sRGBToXYZD65(_ color: ColorValue) -> (x: Double, y: Double, z: Double) {
        let red = sRGBToLinear(color.red)
        let green = sRGBToLinear(color.green)
        let blue = sRGBToLinear(color.blue)
        return (
            0.4124564 * red + 0.3575761 * green + 0.1804375 * blue,
            0.2126729 * red + 0.7151522 * green + 0.0721750 * blue,
            0.0193339 * red + 0.1191920 * green + 0.9503041 * blue
        )
    }

    static func xyzD65ToSRGB(x: Double, y: Double, z: Double, alpha: Double = 1) -> ColorValue {
        let red = 3.2404542 * x - 1.5371385 * y - 0.4985314 * z
        let green = -0.9692660 * x + 1.8760108 * y + 0.0415560 * z
        let blue = 0.0556434 * x - 0.2040259 * y + 1.0572252 * z
        return ColorValue(
            red: linearToSRGB(red),
            green: linearToSRGB(green),
            blue: linearToSRGB(blue),
            alpha: alpha
        )
    }

    static func xyzD65ToD50(x: Double, y: Double, z: Double) -> (x: Double, y: Double, z: Double) {
        (
            1.0479298 * x + 0.0229468 * y - 0.0501922 * z,
            0.0296278 * x + 0.9904345 * y - 0.0170738 * z,
            -0.0092430 * x + 0.0150552 * y + 0.7518743 * z
        )
    }

    static func xyzD50ToD65(x: Double, y: Double, z: Double) -> (x: Double, y: Double, z: Double) {
        (
            0.9554734 * x - 0.0230985 * y + 0.0632593 * z,
            -0.0283697 * x + 1.0099955 * y + 0.0210414 * z,
            0.0123140 * x - 0.0205077 * y + 1.3303659 * z
        )
    }

    static func xyzD50ToLab(x: Double, y: Double, z: Double) -> (l: Double, a: Double, b: Double) {
        let fx = labFunction(x / 0.96422)
        let fy = labFunction(y)
        let fz = labFunction(z / 0.82521)
        return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))
    }

    static func labToXYZD50(l: Double, a: Double, b: Double) -> (x: Double, y: Double, z: Double) {
        let fy = (l + 16) / 116
        let fx = fy + a / 500
        let fz = fy - b / 200
        return (
            0.96422 * inverseLabFunction(fx),
            inverseLabFunction(fy),
            0.82521 * inverseLabFunction(fz)
        )
    }

    static func sRGBToOKLab(_ color: ColorValue) -> (l: Double, a: Double, b: Double) {
        let red = sRGBToLinear(color.red)
        let green = sRGBToLinear(color.green)
        let blue = sRGBToLinear(color.blue)
        let l = cubeRoot(0.4122214708 * red + 0.5363325363 * green + 0.0514459929 * blue)
        let m = cubeRoot(0.2119034982 * red + 0.6806995451 * green + 0.1073969566 * blue)
        let s = cubeRoot(0.0883024619 * red + 0.2817188376 * green + 0.6299787005 * blue)
        return (
            0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        )
    }

    static func okLabToSRGB(l: Double, a: Double, b: Double, alpha: Double = 1) -> ColorValue {
        let lComponent = pow(l + 0.3963377774 * a + 0.2158037573 * b, 3)
        let mComponent = pow(l - 0.1055613458 * a - 0.0638541728 * b, 3)
        let sComponent = pow(l - 0.0894841775 * a - 1.2914855480 * b, 3)
        return ColorValue(
            red: linearToSRGB(4.0767416621 * lComponent - 3.3077115913 * mComponent + 0.2309699292 * sComponent),
            green: linearToSRGB(-1.2684380046 * lComponent + 2.6097574011 * mComponent - 0.3413193965 * sComponent),
            blue: linearToSRGB(-0.0041960863 * lComponent - 0.7034186147 * mComponent + 1.7076147010 * sComponent),
            alpha: alpha
        )
    }

    static func sRGBToDisplayP3(_ color: ColorValue) -> ColorValue {
        let xyz = sRGBToXYZD65(color)
        let red = 2.4934969 * xyz.x - 0.9313836 * xyz.y - 0.4027108 * xyz.z
        let green = -0.8294890 * xyz.x + 1.7626640 * xyz.y + 0.0236247 * xyz.z
        let blue = 0.0358458 * xyz.x - 0.0761724 * xyz.y + 0.9568845 * xyz.z
        return ColorValue(
            red: linearToSRGB(red),
            green: linearToSRGB(green),
            blue: linearToSRGB(blue),
            alpha: color.alpha,
            sourceColorSpace: "Display P3"
        )
    }

    static func displayP3ToSRGB(_ color: ColorValue) -> ColorValue {
        let red = sRGBToLinear(color.red)
        let green = sRGBToLinear(color.green)
        let blue = sRGBToLinear(color.blue)
        let x = 0.4865709 * red + 0.2656677 * green + 0.1982173 * blue
        let y = 0.2289746 * red + 0.6917385 * green + 0.0792869 * blue
        let z = 0.0000000 * red + 0.0451134 * green + 1.0439444 * blue
        return xyzD65ToSRGB(x: x, y: y, z: z, alpha: color.alpha)
    }

    private static func labFunction(_ value: Double) -> Double {
        let epsilon = 216.0 / 24_389.0
        let kappa = 24_389.0 / 27.0
        return value > epsilon ? cubeRoot(value) : (kappa * value + 16) / 116
    }

    private static func inverseLabFunction(_ value: Double) -> Double {
        let cube = value * value * value
        let epsilon = 216.0 / 24_389.0
        let kappa = 24_389.0 / 27.0
        return cube > epsilon ? cube : (116 * value - 16) / kappa
    }

    private static func cubeRoot(_ value: Double) -> Double {
        value >= 0 ? pow(value, 1.0 / 3.0) : -pow(-value, 1.0 / 3.0)
    }
}
