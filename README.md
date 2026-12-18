# 隐私相机

锁屏/后台静默拍照录像，音量键或深链接触发。录像中可切前后摄，
可存相册或指定文件夹，带振动反馈。最低 iOS 16.0。

深链接：

- `prefs:root=camera_toggle` 总开关
- `prefs:root=camera_photo` 拍照
- `prefs:root=camera_video` 录像
- `prefs:root=camera_switch` 切摄像头

## 编译

Mac 上 Xcode、Theos、ldid（`brew install ldid`）、python3。

    make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless

编译roothide 用 roothide 版版 Theos：

    make clean
    make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide

产物在 packages/。
