#import <AVFoundation/AVFoundation.h>
NS_ASSUME_NONNULL_BEGIN
CGFloat AGXPortraitAngle(NSObject *coordinator);
float AGXMinimumFNumber(AVCaptureDevice *device);
float AGXMaximumFNumber(AVCaptureDevice *device);
BOOL AGXSetExposure(AVCaptureDevice *device, float aperture, CMTime duration, float iso);
NS_ASSUME_NONNULL_END
