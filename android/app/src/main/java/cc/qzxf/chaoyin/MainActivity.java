package cc.qzxf.chaoyin;

import android.Manifest;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Bundle;
import android.webkit.GeolocationPermissions;

import com.getcapacitor.BridgeActivity;
import com.getcapacitor.BridgeWebChromeClient;

/**
 * 潮音 Android 壳：加载 https://cy.qzxf.cc/。
 *
 * Capacitor 默认不处理 WebView 的定位授权回调，如果不管，
 * navigator.geolocation 会直接被 WebView 拒绝，页面就会卡在“定位门”。
 * 这里接管 onGeolocationPermissionsShowPrompt，并提前申请系统定位权限。
 */
public class MainActivity extends BridgeActivity {
    private static final int REQ_LOCATION = 1001;

    @Override
    public void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        if (getBridge() != null && getBridge().getWebView() != null) {
            getBridge().getWebView().getSettings().setGeolocationEnabled(true);
            getBridge().getWebView().setWebChromeClient(new BridgeWebChromeClient(getBridge()) {
                @Override
                public void onGeolocationPermissionsShowPrompt(String origin,
                                                               GeolocationPermissions.Callback callback) {
                    requestLocationPermission();
                    callback.invoke(origin, true, false);
                }
            });
        }
        requestLocationPermission();
    }

    private void requestLocationPermission() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            if (checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION)
                    != PackageManager.PERMISSION_GRANTED) {
                requestPermissions(new String[]{
                        Manifest.permission.ACCESS_FINE_LOCATION,
                        Manifest.permission.ACCESS_COARSE_LOCATION
                }, REQ_LOCATION);
            }
        }
    }
}
