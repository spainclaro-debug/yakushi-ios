#import "YKQRCode.h"
#include "vendor/qrcodegen.h"

UIImage *YKQRCodeImage(NSString *text, CGFloat pixelSize) {
    const char *utf8 = text.UTF8String;
    if (!utf8) { return nil; }

    uint8_t modules[qrcodegen_BUFFER_LEN_MAX];
    uint8_t scratch[qrcodegen_BUFFER_LEN_MAX];
    bool ok = qrcodegen_encodeText(utf8, scratch, modules, qrcodegen_Ecc_MEDIUM,
                                   qrcodegen_VERSION_MIN, qrcodegen_VERSION_MAX,
                                   qrcodegen_Mask_AUTO, true);
    if (!ok) { return nil; }

    int size = qrcodegen_getSize(modules);
    NSInteger scale = MAX(1, (NSInteger)floor(pixelSize / (size + 8)));
    NSInteger dimension = (size + 8) * scale;

    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, dimension, dimension, 8, 0,
                                                 colorSpace, kCGImageAlphaNoneSkipLast);
    CGColorSpaceRelease(colorSpace);
    if (!context) { return nil; }

    // White background, quiet zone included.
    CGContextSetRGBFillColor(context, 1, 1, 1, 1);
    CGContextFillRect(context, CGRectMake(0, 0, dimension, dimension));
    CGContextSetRGBFillColor(context, 0, 0, 0, 1);

    // Flip vertically: CGBitmapContext's origin is bottom-left, QR row 0 is top.
    for (int y = 0; y < size; y++) {
        for (int x = 0; x < size; x++) {
            if (!qrcodegen_getModule(modules, x, y)) { continue; }
            CGRect rect = CGRectMake((x + 4) * scale,
                                     (size - 1 - y + 4) * scale,
                                     scale, scale);
            CGContextFillRect(context, rect);
        }
    }

    CGImageRef imageRef = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    UIImage *image = imageRef ? [UIImage imageWithCGImage:imageRef] : nil;
    if (imageRef) { CGImageRelease(imageRef); }
    return image;
}
