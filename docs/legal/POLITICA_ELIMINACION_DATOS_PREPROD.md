# Política de Tratamiento y Eliminación de Datos de Prueba (Preproducción)

> **[BORRADOR — PENDIENTE DE VALIDACIÓN HUMANA Y LEGAL]**

- **Responsable:** `[PENDIENTE DE VALIDACIÓN]`
- **Contacto para solicitudes de eliminación:** `[PENDIENTE DE VALIDACIÓN]`

## 1. Retención durante la ventana de pruebas

- Los datos sintéticos generados en PostgreSQL (`metricasg_preprod`) y el almacenamiento privado de evidencias (`/data/evidences`) se conservan únicamente durante la fase activa de preproducción.
- Los respaldos lógicos cifrados (AES-256) en Amazon S3 privado mantienen retención objetivo de **7 diarios y 4 semanales**.

## 2. Eliminación al cierre del entorno temporal

1. Antes del vencimiento del AWS Free Plan o del cierre definitivo de GATE-R07, se ejecutará un respaldo cifrado final fuera de AWS únicamente si se requiere evidencia de auditoría académica (`backup.sh --offsite-export`).
2. Posteriormente se eliminarán los objetos de respaldo en S3, los volúmenes EBS/Docker de la instancia EC2 y las identidades de prueba temporales.
3. En caso de ingreso accidental de datos reales por un participante, el administrador procederá a la eliminación inmediata en base de datos, almacenamiento de evidencias y rotación de respaldos afectados.
