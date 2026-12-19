import com.android.apksig.ApkSigner;
import com.android.apksig.ApkVerifier;
import java.io.File;
import java.io.FileInputStream;
import java.nio.file.Files;
import java.security.KeyFactory;
import java.security.PrivateKey;
import java.security.cert.CertificateFactory;
import java.security.cert.X509Certificate;
import java.security.spec.PKCS8EncodedKeySpec;
import java.util.Collections;

/** Build-only tool. Verify the resource overlay and the separate LSPosed APK. */
public final class Sign {
    public static void main(String[] args) throws Exception {
        PrivateKey key = KeyFactory.getInstance("RSA").generatePrivate(
                new PKCS8EncodedKeySpec(Files.readAllBytes(new File(args[0]).toPath())));
        X509Certificate cert;
        try (FileInputStream in = new FileInputStream(args[1])) {
            cert = (X509Certificate) CertificateFactory.getInstance("X.509").generateCertificate(in);
        }
        ApkSigner.SignerConfig signer = new ApkSigner.SignerConfig.Builder(
                "motion", key, Collections.singletonList(cert)).build();
        File apk = new File(args[3]);
        new ApkSigner.Builder(Collections.singletonList(signer))
                .setInputApk(new File(args[2])).setOutputApk(apk)
                .setMinSdkVersion(37).setV1SigningEnabled(false)
                .setV2SigningEnabled(true).setV3SigningEnabled(true)
                .setV4SigningEnabled(false).build().sign();
        ApkVerifier.Result result = new ApkVerifier.Builder(apk).setMinCheckedPlatformVersion(37)
                .setMaxCheckedPlatformVersion(37).build().verify();
        if (!result.isVerified() || !result.isVerifiedUsingV3Scheme()
                || !result.getSignerCertificates().contains(cert))
            throw new IllegalStateException("Signature check failed: " + result.getAllErrors());
        System.out.println("APK signature verified (APK v3)");
    }
}
