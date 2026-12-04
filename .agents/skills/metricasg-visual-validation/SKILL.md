---
name: metricasg-visual-validation
description: Verifica calidad visual MetricASG mediante fixtures, capturas, regresiones y gates de aprobación.
---
# metricasg-visual-validation

Lee VISUAL_ACCEPTANCE_CRITERIA.md, RESPONSIVE_LAYOUTS.md y SCREEN_SPECIFICATIONS.md. Distingue PASS automatizado, visual y físico. No declarar cerrado por compilar. No cambiar goldens sin aprobación. Entrega matriz, diff, pruebas, capturas y bloqueos; detenerse tras piloto hasta aprobación humana.

Las referencias nombradas se encuentran en `docs/mobile/design/` relativo a la raíz del workspace (excepto AGENTS.md indicado). Lee únicamente las pertinentes. La instrucción del usuario y las restricciones de AGENTS.md prevalecen. Si no hay autorización explícita de implementación, limitarse a inspección de solo lectura. No modificar otros módulos automáticamente.
