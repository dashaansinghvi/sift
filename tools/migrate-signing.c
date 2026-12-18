#include <CommonCrypto/CommonDigest.h>
#include <Security/Security.h>
#include <stdio.h>
#include <stdlib.h>
#include <strings.h>

static void require(const char *operation, OSStatus status) {
    if (status == errSecSuccess) return;
    char message[256] = "";
    CFStringRef error = SecCopyErrorMessageString(status, NULL);
    if (error) {
        CFStringGetCString(error, message, sizeof(message), kCFStringEncodingUTF8);
        CFRelease(error);
    }
    fprintf(stderr, "%s: %s (%d)\n", operation, message, (int)status);
    exit(1);
}

static SecIdentityRef find_identity(SecKeychainRef source, const char *fingerprint) {
    SecIdentitySearchRef search = NULL;
    require("Search login keychain", SecIdentitySearchCreate(source, CSSM_KEYUSE_SIGN, &search));
    SecIdentityRef identity = NULL;
    OSStatus status;
    while ((status = SecIdentitySearchCopyNext(search, &identity)) == errSecSuccess) {
        SecCertificateRef certificate = NULL;
        require("Read certificate", SecIdentityCopyCertificate(identity, &certificate));
        CFDataRef der = SecCertificateCopyData(certificate);
        unsigned char digest[CC_SHA1_DIGEST_LENGTH];
        CC_SHA1(CFDataGetBytePtr(der), (CC_LONG)CFDataGetLength(der), digest);
        CFRelease(der);
        CFRelease(certificate);
        char hex[2 * CC_SHA1_DIGEST_LENGTH + 1];
        for (size_t i = 0; i < sizeof(digest); i++) {
            snprintf(hex + 2 * i, 3, "%02x", digest[i]);
        }
        if (strcasecmp(hex, fingerprint) == 0) {
            CFRelease(search);
            return identity;
        }
        CFRelease(identity);
    }
    require("Find original Sift identity", status);
    return NULL;
}

int main(int argc, char **argv) {
    if (argc != 4) return 2;
    require("Disable Keychain dialogs during lookup", SecKeychainSetUserInteractionAllowed(false));
    SecKeychainRef source = NULL;
    require("Open source keychain", SecKeychainOpen(argv[1], &source));
    SecIdentityRef identity = find_identity(source, argv[3]);

    SecTrustedApplicationRef codesign = NULL;
    require("Find codesign", SecTrustedApplicationCreateFromPath("/usr/bin/codesign", &codesign));
    const void *apps[] = {codesign};
    CFArrayRef trusted = CFArrayCreate(NULL, apps, 1, &kCFTypeArrayCallBacks);
    SecAccessRef access = NULL;
    require("Create signing ACL", SecAccessCreate(CFSTR("Sift Local Signing"), trusted, &access));

    // Both the temporary PKCS#12 blob and its wrapping passphrase stay in this process.
    unsigned char random[32];
    char wrapping[2 * sizeof(random) + 1];
    require("Generate wrapping passphrase", SecRandomCopyBytes(kSecRandomDefault, sizeof(random), random));
    for (size_t i = 0; i < sizeof(random); i++) {
        snprintf(wrapping + 2 * i, 3, "%02x", random[i]);
    }
    SecItemImportExportKeyParameters params = {
        .version = SEC_KEY_IMPORT_EXPORT_PARAMS_VERSION,
        .passphrase = CFStringCreateWithCString(NULL, wrapping, kCFStringEncodingUTF8),
        .accessRef = access,
    };
    CFDataRef archive = NULL;
    require("Allow one-time export approval", SecKeychainSetUserInteractionAllowed(true));
    require("Export original Sift identity", SecItemExport(identity, kSecFormatPKCS12, 0, &params, &archive));
    require("Disable further Keychain dialogs", SecKeychainSetUserInteractionAllowed(false));

    SecKeychainRef destination = NULL;
    require("Create dedicated keychain", SecKeychainCreate(argv[2], 0, "", false, NULL, &destination));
    SecExternalFormat format = kSecFormatPKCS12;
    OSStatus status = SecItemImport(archive, NULL, &format, NULL, 0, &params, destination, NULL);
    if (status != errSecSuccess) {
        require("Discard incomplete dedicated keychain", SecKeychainDelete(destination));
        require("Import original Sift identity", status);
    }
    return 0;
}
