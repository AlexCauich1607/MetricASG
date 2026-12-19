# Pruebas de Carga k6 — GATE-R07 (DEC-R07-06-A)

## Escenarios disponibles (`K6_PROFILE`)

| Perfil | VUs | Duración | Clasificación |
| :--- | :--- | :--- | :--- |
| `1vu_2m` | 1 | 2 min | Smoke / línea base |
| `5vu_5m` | 5 | 5 min | Carga ligera |
| `10vu_10m` | 10 | 10 min | **Objetivo obligatorio propuesto** |
| `25vu_10m` | 25 | 10 min | Caracterización adicional |
| `50vu_5m` | 50 | 5 min | Caracterización de estrés |

## Umbrales de API convencional

- `p(95) <= 1000 ms` (`api_req_duration`)
- `p(99) <= 2500 ms` (`api_req_duration`)
- Errores inesperados `< 1%` (`api_errors`, con aborto seguro si supera el umbral)
- PDF (`pdf_req_duration`) y evidencias (`evidence_req_duration`) se miden en métricas separadas.
- **Modalidades de IA (no equivalentes):**
  - `AI_ENABLED=false` (**IA deshabilitada**): usada en pruebas de carga k6 para evitar tráfico hacia Gemini real.
  - **IA simulada** (mock/fake en pruebas unitarias/regresión): verifica el adaptador sin consumir cuota real.
  - **IA real** (Gemini): reservada únicamente para aceptación controlada con datos sintéticos (DEC-R07-07-A).

## Ejecución (solo cuando se autorice B3.5)

```bash
k6 run \
  -e K6_TARGET_BASE_URL=https://<DOMINIO_CONFIRMADO> \
  -e K6_ALLOW_PREPROD=true \
  -e K6_PROFILE=10vu_10m \
  -e K6_TEST_EMAIL=<usuario_sintetico> \
  -e K6_TEST_PASSWORD=<password_sintetico> \
  deploy/preprod/k6/preprod_load.js
```
