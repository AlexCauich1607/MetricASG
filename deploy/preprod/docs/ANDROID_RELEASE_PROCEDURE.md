# Procedimiento de Compilación APK Release — GATE-R07 (DEC-R07-08-A)

> **Estado:** Procedimiento preparado. **No compilar el APK release definitivo** ni declarar cerrada la aceptación residual de GATE-R06 (`ACC-R06-01` a `ACC-R06-18`) hasta contar con el dominio HTTPS de preproducción operativo y ejecutar el protocolo físico.

## 1. Requisitos del keystore existente

- Ruta esperada: `%USERPROFILE%\.metricasg\signing\metricasg-release.p12`
- Alias: `metricasg-release`
- Huella SHA-256 esperada:
  `6D:6A:85:EB:CF:84:F4:84:81:E4:E4:0D:AE:42:C9:68:C3:B6:07:28:EF:3E:EB:37:4E:B4:43:02:85:11:86:FD`
- **Prohibido:** regenerar el certificado, copiar el keystore al repositorio, al servidor EC2, a logs o a archivos ZIP de evidencias.

## 2. Verificación previa del certificado

```powershell
keytool -list -v -keystore "$env:USERPROFILE\.metricasg\signing\metricasg-release.p12" -storetype PKCS12 -alias metricasg-release
```

Confirmar que la huella SHA-256 coincide exactamente con la esperada antes de compilar.

## 3. Compilación release con `API_BASE_URL` HTTPS obligatorio

El contrato `Mobile/metric_asg/lib/app/config/env.dart` exige esquema `https` en compilaciones release (`isRelease && scheme != 'https'`).

```powershell
cd Mobile\metric_asg
$env:METRICASG_KEYSTORE_PATH = "$env:USERPROFILE\.metricasg\signing\metricasg-release.p12"
$env:METRICASG_KEYSTORE_PASSWORD = "<PASSWORD_KEYSTORE>"
$env:METRICASG_KEY_ALIAS = "metricasg-release"
$env:METRICASG_KEY_PASSWORD = "<PASSWORD_KEY>"

flutter build apk --release --dart-define=API_BASE_URL=https://<DOMINIO_CONFIRMADO>
```

## 4. Verificación de firma del APK generado

```powershell
apksigner verify --print-certs build\app\outputs\flutter-apk\app-release.apk
```

## 5. Criterios pendientes de aceptación física (R06 -> R07)

Preservar y ejecutar en dispositivo físico Android contra el entorno HTTPS real los criterios `ACC-R06-01` a `ACC-R06-18` definidos en el protocolo de GATE-R06 antes de emitir veredicto sobre la aceptación móvil.
