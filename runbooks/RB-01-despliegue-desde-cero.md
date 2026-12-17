# RB-01: Despliegue desde cero

- **Última revisión:** 2026-12-17
- **Responsable:** Gonzalo Arauz Hernandez
- **Entorno probado:** Fedora, Docker 29.7.2, k3d v5.9.0, kubectl v1.37.1, GNU Make 4.4.1

## Propósito

Levantar mini-nortelog-k8s desde un equipo sin clúster hasta tener las tres URLs
funcionando, y saber qué hacer si algo falla.

## Cuándo usarlo

- Primer despliegue tras clonar el repositorio.
- Reconstruir el entorno tras `make destroy` o tras un clúster dañado.

**Aviso:** `make destroy` borra el clúster y **los datos de PostgreSQL**
(Prueba 6, nivel c). Este runbook no restaura datos: no hay copias de seguridad.

## Requisitos

- Docker en marcha y utilizable sin `sudo` (`docker ps` no debe dar error).
- k3d, kubectl, make y curl instalados.
- Acceso a Docker Hub desde el equipo.
- El puerto 8080 del equipo libre.
- Unos 1,1 GiB de memoria libres para los contenedores del clúster (medido
  con todo desplegado y sin carga).

## Pasos

### 1. Comprobar el equipo

```bash
docker ps
k3d version
kubectl version --client
make --version
ss -ltn | grep 8080
```

**Esperado:** los cuatro primeros comandos funcionan. El último **no** debe
mostrar nada; si muestra una línea, otro programa usa el puerto 8080 y hay que
liberarlo o cambiar el puerto en `k3d/cluster.yaml`.

### 2. Clonar y preparar las credenciales

```bash
git clone https://github.com/GonAHturnip/mini-nortelog-k8s.git
cd mini-nortelog-k8s
cp .env.example .env
```

Se pueden cambiar los valores de `.env` (usuario, contraseña y base de datos de
PostgreSQL). El fichero `.env` está en `.gitignore` y no debe subirse a Git.

### 3. Crear el clúster

```bash
make cluster
```

**Esperado:** termina con `Cluster 'mini-nortelog' created successfully!`
(unos 20 s). Después:

```bash
kubectl config current-context
kubectl get nodes
```

El contexto debe ser `k3d-mini-nortelog` y los tres nodos (`server-0`,
`agent-0`, `agent-1`) deben estar `Ready`.

### 4. Cargar las imágenes en los nodos

```bash
make images
```

**Esperado:** unos 40 s. No debe aparecer ninguna línea `ERRO`.
**Comprobar siempre el resultado real**, no el mensaje final:

```bash
for n in server-0 agent-0 agent-1; do
  echo "== $n"
  docker exec k3d-mini-nortelog-$n crictl images | grep -E 'nginx|whoami|postgres|adminer|mirrored-library-traefik'
done
```

Los **tres nodos** deben listar las cinco imágenes: nginx, whoami, postgres,
adminer y `rancher/mirrored-library-traefik`.

Este paso es opcional (sin él, cada nodo descarga sus imágenes), pero evita
depender de que cada nodo llegue a Docker Hub.

### 5. Crear el Secret

```bash
make secret
```

**Esperado:** `namespace/mini-nortelog created` (o `unchanged`) y
`secret/postgres-credentials created`. Debe ejecutarse **antes** de
`make deploy`: PostgreSQL lee sus credenciales de ese Secret (no se ha
comprobado qué ocurre si falta).

### 6. Desplegar

```bash
make deploy
```

**Esperado:** crea los objetos y termina con cuatro líneas `condition met`
(adminer, envios, postgres, web). Espera hasta 180 s.

### 7. Verificar

```bash
make test
```

**Esperado:**

```
OK  web.nortelog.localhost
OK  envios.nortelog.localhost
OK  adminer.nortelog.localhost
```

Y en el navegador:

- http://web.nortelog.localhost:8080
- http://envios.nortelog.localhost:8080
- http://adminer.nortelog.localhost:8080

En Adminer: sistema **PostgreSQL**, servidor `postgres` (ya viene
rellenado) y el usuario, contraseña y base de datos del `.env`.

Comprobación opcional de la base de datos:

```bash
kubectl -n mini-nortelog exec deploy/postgres -- sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "select version();"'
```

## Tiempos de referencia

Medidos en el equipo de pruebas, desde el clúster borrado hasta las tres URLs
funcionando:

| Secuencia | Tiempo |
|---|---|
| `make cluster secret deploy test` | 59 s y 65 s (dos medidas) |
| `make cluster images secret deploy test` | 65 s |

Una diferencia de unos 5 s entre medidas iguales es normal.

## Parar, arrancar y borrar

```bash
make stop      # para el clúster sin borrarlo (los datos se conservan)
make start     # lo arranca de nuevo
make destroy   # borra el clúster y los datos de PostgreSQL
```

Tras `make destroy`, repetir desde el paso 3 (hay que volver a ejecutar
`make secret`, porque el Secret también se borra).

## Problemas conocidos

Todos los de esta lista se han observado en las pruebas, salvo los marcados
como *preventivo*.

### Un Pod se queda en `ImagePullBackOff`

**Síntoma:** `kubectl -n mini-nortelog get pods` muestra `ImagePullBackOff`.

**Diagnóstico:**

```bash
kubectl -n mini-nortelog describe pod <pod> | tail -8
docker exec k3d-mini-nortelog-server-0 nslookup registry-1.docker.io | tail -3
```

Si el error es `lookup registry-1.docker.io: Try again` y el `nslookup` falla
con `SERVFAIL` en ese nodo, el nodo no tiene DNS (Prueba 4 y 5). Se observó
en `server-0`, con `NO EXTERNAL NAMESERVERS DEFINED` en su
`/etc/resolv.conf`.

**Solución:**

1. Cargar las imágenes: `make images` (y comprobarlo con `crictl`, paso 4).
2. Borrar el Pod atascado para que se recree: `kubectl -n <namespace> delete pod <pod>`.
3. Si el DNS del nodo sigue roto, parar y arrancar el clúster
   (`make stop` y `make start`). En las pruebas, reiniciar el clúster
   arregló el DNS de `server-0`. No se ha averiguado por qué ese nodo
   quedó sin servidor DNS.

### `make images` termina bien pero los nodos no tienen las imágenes

**Síntoma:** aparecen líneas `ERRO ... content digest ... not found` aunque el
mensaje final dice `Successfully imported`.

**Causa probable:** `docker save` sin `--platform` con el almacén de imágenes
de containerd (`docker info -f '{{ .DriverStatus }}'` muestra
`io.containerd.snapshotter.v1`). El objetivo actual del Makefile ya usa
`--platform`.

**Qué hacer:** comprobar siempre con `crictl` (paso 4). Si faltan imágenes,
revisar la versión de Docker y que `make images` no muestre `ERRO`.

### Las tres URLs dan `000` o no responden tras parar un nodo

**Causa:** Traefik tiene una sola réplica y su Pod estaba en el nodo parado.
Kubernetes espera unos 300 s antes de recolocar los Pods de un nodo caído; en
la prueba, la recuperación completa tardó unos 8 minutos.

**Qué hacer:** esperar y vigilar dónde se recoloca:

```bash
kubectl get nodes
kubectl -n kube-system get pods -o wide | grep traefik
```

Si el Pod nuevo de Traefik queda en `ImagePullBackOff`, ver la sección
anterior. Arrancar de nuevo el nodo parado **no** devuelve los Pods a él.

### Tras `make destroy` no están los datos de la base de datos

**Es lo esperado.** `local-path` guarda los datos en un volumen del contenedor
de cada nodo, y `make destroy` los elimina. Los datos sí sobreviven a borrar el
Pod y a `make stop` / `make start`. Se necesitaría una copia de seguridad
(`pg_dump`), que no está implementada.

### `kubectl` apunta a otro clúster

**Síntoma:** `kubectl get nodes` muestra nodos que no son `k3d-mini-nortelog-*`.

**Solución:**

```bash
kubectl config get-contexts
kubectl config use-context k3d-mini-nortelog
```

Al crear un clúster, k3d cambia el contexto al nuevo; si hay otros clústeres en
el equipo conviene comprobarlo antes de aplicar nada.

### `make deploy` se queda esperando (*preventivo*)

El `kubectl wait` espera 180 s. Si caduca, ver qué Pod no arranca:

```bash
kubectl -n mini-nortelog get pods -o wide
kubectl -n mini-nortelog describe pod <pod> | tail -15
```

### `make` falla con `missing separator` (*preventivo*)

Las líneas de comandos de un Makefile deben empezar con un **tabulador**, no
con espacios. Comprobarlo con `cat -A Makefile | grep kubectl` (cada línea debe
empezar por `^I`).

## Notas de seguridad

- No subir `.env` ni ningún kubeconfig a Git: contienen credenciales
  (están en `.gitignore`).
- Los valores de `.env.example` son solo de ejemplo. Los usa el CI, no deben
  usarse en un entorno real.
- No se han hecho pruebas de seguridad más allá de la búsqueda de secretos con
  gitleaks en el CI.
