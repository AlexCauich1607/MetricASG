# Runbook de Operación EC2 Bajo Demanda (GATE-R07)

**Referencia:** DEC-R07-01-D (`m7i-flex.large`, 2 vCPU, 8 GiB RAM, EBS gp3 40 GiB cifrado, Ubuntu 24.04 LTS), DEC-R07-02-A (Elastic IP + DuckDNS + Caddy).

> **Advertencia crítica:** **Stop** detiene la instancia conservando el volumen EBS raíz/datos y la Elastic IP asociada. **Terminate** destruye la instancia y (según configuración) los volúmenes EBS. Nunca ejecutar Terminate mientras existan datos de preproducción sin respaldo verificado fuera de AWS.

## 1. Inicio del servidor (arranque de jornada)

1. Iniciar la instancia EC2 desde consola AWS o CLI (`aws ec2 start-instances --instance-ids <ID>`).
2. Esperar estado `running` y `2/2 checks passed`.
3. Conectar por SSH y verificar servicios Docker Compose:
   ```bash
   cd /opt/metricasg/deploy/preprod
   docker compose --project-name metricasg-gater07 --env-file .env.preprod -f docker-compose.preprod.yml ps
   ```
4. Verificar salud de API, scheduler y HTTPS público:
   ```bash
   docker compose --project-name metricasg-gater07 --env-file .env.preprod -f docker-compose.preprod.yml exec -T api \
     python -c "import urllib.request; print(urllib.request.urlopen('http://127.0.0.1:8000/health/ready', timeout=3).read().decode())"
   docker compose --project-name metricasg-gater07 --env-file .env.preprod -f docker-compose.preprod.yml exec -T reminder_scheduler \
     python -m app.commands.run_reminder_scheduler --healthcheck
   curl -fsSI "https://${METRICASG_DOMAIN}/health"
   ```

## 2. Detención ordenada al cierre de jornada

1. Ejecutar respaldo coordinado hacia S3 privado:
   ```bash
   ./deploy/preprod/scripts/backup.sh --label eod
   ```
2. Detener los servicios de forma ordenada (sin `-v`):
   ```bash
   docker compose --project-name metricasg-gater07 --env-file deploy/preprod/.env.preprod -f deploy/preprod/docker-compose.preprod.yml stop
   ```
3. Ejecutar **Stop instance** en AWS (nunca Terminate).

## 3. Reanudación y comprobación de HTTPS

1. Al iniciar la instancia, `restart: unless-stopped` arrancará los contenedores si no fueron detenidos manualmente; si se ejecutó `stop`, levantar con:
   ```bash
   docker compose --project-name metricasg-gater07 --env-file deploy/preprod/.env.preprod -f deploy/preprod/docker-compose.preprod.yml up -d
   ```
2. Confirmar que el registro DuckDNS apunta a la Elastic IP y que Caddy responde por HTTPS con certificado vigente.

## 4. Recuperación ante fallos del scheduler

1. Revisar estado y logs del scheduler:
   ```bash
   docker compose --project-name metricasg-gater07 --env-file deploy/preprod/.env.preprod -f deploy/preprod/docker-compose.preprod.yml logs --tail=100 reminder_scheduler
   ```
2. Si el heartbeat está vencido o detenido, reiniciar únicamente el servicio:
   ```bash
   docker compose --project-name metricasg-gater07 --env-file deploy/preprod/.env.preprod -f deploy/preprod/docker-compose.preprod.yml restart reminder_scheduler
   ```
3. El transactional outbox (`email_outbox`) recupera automáticamente los leases expirados sin duplicar envíos.

## 5. Cierre definitivo del entorno temporal (antes de vencer Free Plan)

1. Ejecutar respaldo cifrado con exportación fuera de AWS:
   ```bash
   ./deploy/preprod/scripts/backup.sh --label final-archive --offsite-export /mnt/offsite-usb-or-scp
   ```
2. Verificar restauración en el proyecto aislado `metricasg-gater07-restore` antes de desmantelar AWS.
