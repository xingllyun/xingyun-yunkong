#import "ZSignBridge.h"

#if __has_include("bundle.h") && __has_include("openssl.h")
#import "bundle.h"
#import "openssl.h"
#import "common/archive.h"
#import "common/fs.h"
#import "common/log.h"
#import "common/util.h"
#define XY_ZSIGN_AVAILABLE 1
#else
#define XY_ZSIGN_AVAILABLE 0
#endif

static NSError *XYMakeError(NSString *message) {
    return [NSError errorWithDomain:@"com.xingyun.yunkong.zsign" code:1 userInfo:@{NSLocalizedDescriptionKey: message}];
}

@implementation ZSignBridge

+ (BOOL)isAvailable {
#if XY_ZSIGN_AVAILABLE
    return YES;
#else
    return NO;
#endif
}

+ (BOOL)signIPA:(NSString *)ipaPath
     outputPath:(NSString *)outputPath
        p12Path:(NSString *)p12Path
    p12Password:(NSString *)password
  provisionPath:(NSString *)provisionPath
       bundleId:(NSString *)bundleId
    displayName:(NSString *)displayName
        version:(NSString *)version
          build:(NSString *)build
          error:(NSError **)error {
#if XY_ZSIGN_AVAILABLE
    std::string workFolder;
    try {
        ZLog::SetLogLever(ZLog::E_ERROR);
        workFolder = ZFile::GetRealPathV("%s/zsign_%llu", NSTemporaryDirectory().UTF8String, ZUtil::GetMicroSecond());
        if (!Zip::Extract(ipaPath.UTF8String, workFolder.c_str())) {
            if (error) *error = XYMakeError(@"解压 IPA 失败");
            return NO;
        }

        ZSignAsset asset;
        // 只使用 ZSign 的签名能力，不启用其 dylib 注入参数，避免与强加载注入冲突
        if (!asset.Init("", p12Path.UTF8String, provisionPath.UTF8String, "", password.UTF8String, false, false, false)) {
            ZFile::RemoveFolder(workFolder.c_str());
            if (error) *error = XYMakeError(@"证书或描述文件解析失败，请检查 p12 密码与文件");
            return NO;
        }

        ZBundle bundle;
        bundle.m_bEnableDocuments = false;
        std::string strBundleId = bundleId.length > 0 ? bundleId.UTF8String : "";
        std::string strVersion = version.length > 0 ? version.UTF8String : "";
        std::string strDisplayName = displayName.length > 0 ? displayName.UTF8String : "";
        std::vector<std::string> noDylibs;
        std::vector<std::string> noRemove;
        bool ok = bundle.SignFolder(&asset, workFolder, strBundleId, strVersion, strDisplayName,
                                    noDylibs, noRemove, true, false, false, false);
        if (!ok) {
            ZFile::RemoveFolder(workFolder.c_str());
            if (error) *error = XYMakeError(@"ZSign 签名失败，请确认证书、描述文件与 Bundle ID 匹配");
            return NO;
        }

        size_t payloadPos = bundle.m_strAppFolder.rfind("Payload");
        if (payloadPos == std::string::npos || payloadPos == 0) {
            ZFile::RemoveFolder(workFolder.c_str());
            if (error) *error = XYMakeError(@"签名结果中未找到 Payload 目录");
            return NO;
        }
        std::string baseFolder = bundle.m_strAppFolder.substr(0, payloadPos - 1);
        ZFile::RemoveFile(outputPath.UTF8String);
        if (!Zip::Archive(baseFolder, outputPath.UTF8String, 5)) {
            ZFile::RemoveFolder(workFolder.c_str());
            if (error) *error = XYMakeError(@"签名后重新打包失败");
            return NO;
        }
        ZFile::RemoveFolder(workFolder.c_str());
        return YES;
    } catch (const std::exception &e) {
        if (!workFolder.empty()) {
            ZFile::RemoveFolder(workFolder.c_str());
        }
        if (error) *error = XYMakeError([NSString stringWithFormat:@"签名异常：%s", e.what()]);
        return NO;
    } catch (...) {
        if (!workFolder.empty()) {
            ZFile::RemoveFolder(workFolder.c_str());
        }
        if (error) *error = XYMakeError(@"签名发生未知异常");
        return NO;
    }
#else
    if (error) {
        *error = XYMakeError(@"未集成 ZSign 签名引擎。请参考 ios/ThirdParty/README.md 将 ZSign 源码与 OpenSSL 静态库加入工程后重新构建。");
    }
    return NO;
#endif
}

@end
