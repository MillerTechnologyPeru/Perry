// Verify that the typed Core Image API and KVC share the same gradient inputs.
#import <CoreImage/CoreImage.h>
#import <CoreImage/CIFilterBuiltins.h>

int main(void) {
    CIFilter<CILinearGradient> *gradient = [CIFilter linearGradientFilter];
    if (gradient.point0.x != 0 || gradient.point1.y != 200) return 1;
    gradient.point0 = CGPointMake(0.5, 0.5);
    gradient.point1 = CGPointMake(2.5, 0.5);
    CIVector *start = [gradient valueForKey:@"inputPoint0"];
    if (start.X != 0.5 || start.Y != 0.5 || gradient.point1.x != 2.5) return 2;
    [gradient setValue:[CIVector vectorWithX:2.5 Y:1.5] forKey:@"inputPoint1"];
    if (gradient.point1.y != 1.5) return 3;
    gradient.point1 = CGPointMake(2.5, 0.5);
    CIColor *red = [CIColor redColor], *blue = [CIColor blueColor];
    gradient.color0 = red;
    gradient.color1 = blue;
    if (gradient.color0 != red || gradient.color1 != blue) return 4;

    unsigned char pixels[12] = {0};
    CIContext *context = [CIContext contextWithOptions:nil];
    [context render:gradient.outputImage toBitmap:pixels rowBytes:12
             bounds:CGRectMake(0, 0, 3, 1) format:kCIFormatRGBA8 colorSpace:nil];
    if (pixels[0] != 255 || pixels[2] != 0 || pixels[3] != 255) return 5;
    if (pixels[4] < 127 || pixels[4] > 128 || pixels[5] != 0 ||
        pixels[6] < 127 || pixels[6] > 128 || pixels[7] != 255) return 6;
    if (pixels[8] != 0 || pixels[10] != 255 || pixels[11] != 255) return 7;
    return 0;
}
