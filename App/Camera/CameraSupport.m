#import "CameraSupport.h"

// Public iOS 27 selectors. Keep the iOS 17 deployment target and support builds with older SDKs.
@protocol AGXRotation <NSObject>
- (CGFloat)videoRotationAngleRelativeToDeviceOrientation:(AVCaptureVideoOrientation)orientation;
@end
@protocol AGXFormat <NSObject>
@property(nonatomic,readonly) float minLensAperture;
@property(nonatomic,readonly) float maxLensAperture;
- (BOOL)supportsExposureModeCustomWithLensAperture:(float)aperture duration:(CMTime)duration ISO:(float)iso;
@end
@protocol AGXCamera <NSObject>
- (void)setExposureModeCustomWithLensAperture:(float)aperture duration:(CMTime)duration ISO:(float)iso completionHandler:(void (^)(CMTime))handler;
@end

CGFloat AGXPortraitAngle(NSObject *coordinator) {
    if (@available(iOS 27.0, *)) {
        if ([coordinator respondsToSelector:@selector(videoRotationAngleRelativeToDeviceOrientation:)])
            return [(id<AGXRotation>)coordinator videoRotationAngleRelativeToDeviceOrientation:AVCaptureVideoOrientationPortrait];
    }
    return -1;
}
static BOOL variableLens(AVCaptureDevice *device) {
    if (@available(iOS 27.0, *)) {
        id<AGXFormat> fmt = (id)device.activeFormat;
        return [fmt respondsToSelector:@selector(minLensAperture)] &&
               [fmt respondsToSelector:@selector(maxLensAperture)] &&
               [fmt respondsToSelector:@selector(supportsExposureModeCustomWithLensAperture:duration:ISO:)] &&
               [device respondsToSelector:@selector(setExposureModeCustomWithLensAperture:duration:ISO:completionHandler:)] &&
               fmt.minLensAperture > 0 && fmt.maxLensAperture > fmt.minLensAperture;
    }
    return NO;
}
float AGXMinimumFNumber(AVCaptureDevice *device) {
    return variableLens(device) ? [(id<AGXFormat>)device.activeFormat minLensAperture] : device.lensAperture;
}
float AGXMaximumFNumber(AVCaptureDevice *device) {
    return variableLens(device) ? [(id<AGXFormat>)device.activeFormat maxLensAperture] : device.lensAperture;
}
// Caller holds the configuration lock. Never issue an unsupported combination.
BOOL AGXSetExposure(AVCaptureDevice *device, float aperture, CMTime duration, float iso) {
    if (![device isExposureModeSupported:AVCaptureExposureModeCustom]) return NO;
    if (variableLens(device)) {
        id<AGXFormat> fmt = (id)device.activeFormat;
        if (![fmt supportsExposureModeCustomWithLensAperture:aperture duration:duration ISO:iso]) return NO;
        [(id<AGXCamera>)device setExposureModeCustomWithLensAperture:aperture duration:duration ISO:iso completionHandler:nil];
    } else {
        [device setExposureModeCustomWithDuration:duration ISO:iso completionHandler:nil];
    }
    return YES;
}
