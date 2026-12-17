# Pruebas realizadas

Entorno: Fedora, Docker, k3d v5.9.0, K3s v1.35.5-k3s1, kubectl v1.37.1.
Todos los comandos se ejecutan en el namespace `mini-nortelog`.

## Prueba 1: autorreparación

**Objetivo:** comprobar que el Deployment de la web recrea un Pod cuando
este se borra.

**Comandos:**

```bash
kubectl -n mini-nortelog get pods -l app=web
kubectl -n mini-nortelog delete pod web-86d76768d7-2mh97
kubectl -n mini-nortelog get pods -l app=web
```

**Salida:**

```
$ kubectl -n mini-nortelog get pods -l app=web
NAME                   READY   STATUS    RESTARTS       AGE
web-86d76768d7-2mh97   1/1     Running   2 (130m ago)   36h
web-86d76768d7-x5tnw   1/1     Running   3 (130m ago)   36h

$ kubectl -n mini-nortelog delete pod web-86d76768d7-2mh97
pod "web-86d76768d7-2mh97" deleted from mini-nortelog namespace

$ kubectl -n mini-nortelog get pods -l app=web
NAME                   READY   STATUS    RESTARTS       AGE
web-86d76768d7-4sxqk   1/1     Running   0              8s
web-86d76768d7-x5tnw   1/1     Running   3 (131m ago)   36h
```

**Explicación:** el Deployment `web` declara `replicas: 2`. Un controlador
de Kubernetes compara continuamente el estado deseado (2 Pods) con el real.
Al borrar `web-86d76768d7-2mh97`, el número real bajó a 1 y el controlador
creó un Pod nuevo, `web-86d76768d7-4sxqk`, para volver a 2. Tardó menos de
8 segundos, que es la edad que tenía el Pod nuevo al consultarlo. El Pod
que no se tocó (`x5tnw`) siguió en marcha, así que la web no dejó de
responder en ningún momento. El nombre del Pod nuevo es distinto porque
cada Pod es un objeto nuevo, no una reparación del anterior.

## Prueba 2: reparto de carga

**Objetivo:** comprobar que las peticiones a Envíos se reparten entre los
Pods del Deployment.

**Comandos:**

```bash
kubectl -n mini-nortelog get pods -l app=envios

for i in $(seq 1 12); do
  curl -s -H "Host: envios.nortelog.localhost" http://localhost:8080 | grep Hostname
done

for i in $(seq 1 12); do
  curl -s -H "Host: envios.nortelog.localhost" http://localhost:8080 | grep Hostname
done | sort | uniq -c
```

**Salida:**

```
$ kubectl -n mini-nortelog get pods -l app=envios
NAME                      READY   STATUS    RESTARTS       AGE
envios-746cff867d-974jr   1/1     Running   0              22h
envios-746cff867d-cs2m9   1/1     Running   1 (139m ago)   25h
envios-746cff867d-qbrwk   1/1     Running   2              25h

$ for i in $(seq 1 12); do curl -s -H "Host: envios.nortelog.localhost" http://localhost:8080 | grep Hostname; done
Hostname: envios-746cff867d-qbrwk
Hostname: envios-746cff867d-cs2m9
Hostname: envios-746cff867d-974jr
Hostname: envios-746cff867d-cs2m9
Hostname: envios-746cff867d-974jr
Hostname: envios-746cff867d-qbrwk
Hostname: envios-746cff867d-974jr
Hostname: envios-746cff867d-qbrwk
Hostname: envios-746cff867d-cs2m9
Hostname: envios-746cff867d-qbrwk
Hostname: envios-746cff867d-cs2m9
Hostname: envios-746cff867d-974jr

$ (el mismo bucle) | sort | uniq -c
      4 Hostname: envios-746cff867d-974jr
      4 Hostname: envios-746cff867d-cs2m9
      4 Hostname: envios-746cff867d-qbrwk
```

**Explicación:** `traefik/whoami` responde con el nombre del Pod que atiende
cada petición (`Hostname`), así que sirve para ver el reparto. Las peticiones
entran por el puerto 8080 del equipo, llegan a Traefik a través del balanceador
de k3d, y Traefik las reparte entre los Pods del Service `envios`. En 12
peticiones, cada uno de los 3 Pods atendió exactamente 4. El orden no es
estricto, pero la carga queda repartida de forma uniforme. Esta prueba se hace
a través del Ingress y no con `kubectl port-forward`, porque este último se
queda siempre con un único Pod y no demostraría nada.

## Prueba 3: escalado

**Objetivo:** comprobar que el número de réplicas de Envíos se cambia con un
solo comando, subiendo de 3 a 5 y bajando después a 2.

**Comandos:**

```bash
kubectl -n mini-nortelog scale deployment envios --replicas=5
kubectl -n mini-nortelog get pods -l app=envios
kubectl -n mini-nortelog get pods -l app=envios
kubectl -n mini-nortelog scale deployment envios --replicas=2
kubectl -n mini-nortelog get pods -l app=envios
```

**Salida:**

```
$ kubectl -n mini-nortelog scale deployment envios --replicas=5
deployment.apps/envios scaled

$ kubectl -n mini-nortelog get pods -l app=envios
NAME                      READY   STATUS    RESTARTS        AGE
envios-746cff867d-7zh5x   0/1     Running   0               3s
envios-746cff867d-974jr   1/1     Running   0               22h
envios-746cff867d-cs2m9   1/1     Running   1 (3h15m ago)   26h
envios-746cff867d-q7gtj   0/1     Running   0               3s
envios-746cff867d-qbrwk   1/1     Running   2               26h

$ kubectl -n mini-nortelog get pods -l app=envios
NAME                      READY   STATUS    RESTARTS        AGE
envios-746cff867d-7zh5x   1/1     Running   0               58s
envios-746cff867d-974jr   1/1     Running   0               22h
envios-746cff867d-cs2m9   1/1     Running   1 (3h16m ago)   26h
envios-746cff867d-q7gtj   1/1     Running   0               58s
envios-746cff867d-qbrwk   1/1     Running   2               26h

$ kubectl -n mini-nortelog scale deployment envios --replicas=2
deployment.apps/envios scaled

$ kubectl -n mini-nortelog get pods -l app=envios
NAME                      READY   STATUS    RESTARTS   AGE
envios-746cff867d-974jr   1/1     Running   0          22h
envios-746cff867d-qbrwk   1/1     Running   2          26h
```

**Explicación:** el Deployment `envios` se creó con 3 réplicas. Al pedir 5,
Kubernetes creó 2 Pods nuevos (`7zh5x` y `q7gtj`) y los dejó sin tocar los
tres existentes. A los 3 segundos los nuevos aparecían como `0/1 Running`:
el contenedor ya estaba en marcha, pero aún no había superado la
`readinessProbe`, por lo que el Service no les enviaba tráfico. En la
consulta siguiente ya estaban en `1/1`. Al bajar a 2, el controlador eligió
qué Pods eliminar: desaparecieron los dos nuevos y también `cs2m9`, y se
quedaron `974jr` y `qbrwk`. Este escalado se hizo con `kubectl scale`, un
cambio manual que deja el clúster distinto de lo que declara
`k8s/envios/deployment.yaml` (3 réplicas). Un nuevo `kubectl apply -k k8s`
lo devuelve al estado declarado en Git.

## Prueba 4: actualización y vuelta atrás

**Objetivo:** actualizar la versión de Envíos (de `traefik/whoami:v1.11.0` a
`v1.10.4`), seguir el despliegue con `kubectl rollout status` y volver atrás
con `kubectl rollout undo`.

**Comandos:**

```bash
kubectl -n mini-nortelog get pods -l app=envios
kubectl -n mini-nortelog set image deployment/envios whoami=traefik/whoami:v1.10.4
kubectl -n mini-nortelog annotate deployment envios kubernetes.io/change-cause="Actualiza whoami a v1.10.4" --overwrite
kubectl -n mini-nortelog rollout status deployment/envios
kubectl -n mini-nortelog get deployment envios -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
kubectl -n mini-nortelog rollout history deployment/envios
kubectl -n mini-nortelog rollout undo deployment/envios
kubectl -n mini-nortelog rollout status deployment/envios
kubectl -n mini-nortelog get deployment envios -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
kubectl -n mini-nortelog get pods -l app=envios
kubectl -n mini-nortelog annotate deployment envios kubernetes.io/change-cause="Vuelta atrás a whoami v1.11.0 (rollout undo)" --overwrite
kubectl -n mini-nortelog rollout history deployment/envios
```

**Salida:**

```
$ kubectl -n mini-nortelog get pods -l app=envios
NAME                      READY   STATUS    RESTARTS   AGE
envios-746cff867d-684zl   1/1     Running   0          68s
envios-746cff867d-hh5p8   1/1     Running   0          76s
envios-746cff867d-nvwxj   1/1     Running   0          72s

$ kubectl -n mini-nortelog set image deployment/envios whoami=traefik/whoami:v1.10.4
deployment.apps/envios image updated

$ kubectl -n mini-nortelog annotate deployment envios kubernetes.io/change-cause="Actualiza whoami a v1.10.4" --overwrite
deployment.apps/envios annotated

$ kubectl -n mini-nortelog rollout status deployment/envios
deployment "envios" successfully rolled out

$ kubectl -n mini-nortelog get deployment envios -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
traefik/whoami:v1.10.4

$ kubectl -n mini-nortelog rollout history deployment/envios
REVISION  CHANGE-CAUSE
5         Actualiza whoami a v1.10.4
6         Actualiza whoami a v1.10.4

$ kubectl -n mini-nortelog rollout undo deployment/envios
Warning: resource deployments/envios was previously managed with 'kubectl apply'. Rolling back will not update the kubectl.kubernetes.io/last-applied-configuration annotation, which may cause unexpected behavior on future 'kubectl apply' operations. Consider using 'kubectl apply' with your previous configuration file instead.
deployment.apps/envios rolled back

$ kubectl -n mini-nortelog rollout status deployment/envios
Waiting for deployment "envios" rollout to finish: 1 out of 3 new replicas have been updated...
Waiting for deployment "envios" rollout to finish: 2 out of 3 new replicas have been updated...
Waiting for deployment "envios" rollout to finish: 1 old replicas are pending termination...
deployment "envios" successfully rolled out

$ kubectl -n mini-nortelog get deployment envios -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
traefik/whoami:v1.11.0

$ kubectl -n mini-nortelog get pods -l app=envios
NAME                      READY   STATUS    RESTARTS   AGE
envios-746cff867d-6zwcn   1/1     Running   0          37s
envios-746cff867d-kjlx9   1/1     Running   0          25s
envios-746cff867d-l4kdt   1/1     Running   0          29s

$ kubectl -n mini-nortelog annotate deployment envios kubernetes.io/change-cause="Vuelta atrás a whoami v1.11.0 (rollout undo)" --overwrite
deployment.apps/envios annotated

$ kubectl -n mini-nortelog rollout history deployment/envios
REVISION  CHANGE-CAUSE
6         Actualiza whoami a v1.10.4
7         Vuelta atrás a whoami v1.11.0 (rollout undo)
```

(En el `rollout status` de la vuelta atrás se han omitido líneas
repetidas.)

**Explicación:** `kubectl set image` cambia la imagen en la plantilla del
Deployment y Kubernetes hace una actualización progresiva: crea un
ReplicaSet nuevo con la versión `v1.10.4` y va sustituyendo los Pods antiguos
por los nuevos, sin parar todos a la vez. `rollout status` espera hasta que
termina (`successfully rolled out`). Cada versión de la plantilla queda
guardada como una revisión, y por eso `rollout undo` puede volver atrás de
inmediato, con la imagen `v1.11.0` y 3 Pods nuevos.

Sobre el historial: la columna `CHANGE-CAUSE` copia la anotación
`kubernetes.io/change-cause` que tuviera el Deployment al crear cada revisión.
En la primera consulta, las revisiones 5 y 6 muestran el mismo motivo
porque la anotación se había dejado puesta de un intento anterior y no se
cambió antes de empezar. Tras la vuelta atrás se volvió a anotar con el
motivo correcto. Que la revisión 5 desaparezca y aparezca la 7 es el
comportamiento normal de `rollout undo`: la revisión a la que se vuelve se
renumera como la más reciente.

El aviso (`Warning`) del `undo` indica que el Deployment se creó con
`kubectl apply` y que la vuelta atrás no actualiza la anotación interna
que usa `apply`. Para dejar el clúster coherente con el repositorio se ejecutó
después `kubectl apply -k k8s`, que no cambió nada (`deployment.apps/envios
unchanged`) y dejó el Deployment en `3/3`.

### Incidencia en el primer intento: ImagePullBackOff en server-0

En el primer intento de esta prueba la actualización se quedó atascada. El
`rollout status` repetía `1 old replicas are pending termination...` durante
más de 4 minutos y uno de los Pods nuevos estaba en `ImagePullBackOff`:

```
$ kubectl -n mini-nortelog get pods -l app=envios -o wide
NAME                      READY   STATUS             RESTARTS   AGE     IP           NODE
envios-5d4c5bfbf9-5mn79   1/1     Running            0          5m13s   10.42.0.61   k3d-mini-nortelog-agent-0
envios-5d4c5bfbf9-bggb7   0/1     ImagePullBackOff   0          5m1s    10.42.1.22   k3d-mini-nortelog-server-0
envios-746cff867d-qbrwk   1/1     Running            2          26h     10.42.2.65   k3d-mini-nortelog-agent-1

$ kubectl -n mini-nortelog get events --sort-by=.lastTimestamp | tail -15
[...]
113s   Warning   Failed   pod/envios-5d4c5bfbf9-bggb7   Failed to pull image "traefik/whoami:v1.10.4": failed to pull and unpack image "docker.io/traefik/whoami:v1.10.4": failed to resolve reference "docker.io/traefik/whoami:v1.10.4": failed to do request: Head "https://registry-1.docker.io/v2/traefik/whoami/manifests/v1.10.4": dial tcp: lookup registry-1.docker.io: Try again
45s    Warning   Failed   pod/envios-5d4c5bfbf9-bggb7   Error: ImagePullBackOff

$ docker exec k3d-mini-nortelog-server-0 nslookup registry-1.docker.io
Server:		172.19.0.1
Address:	172.19.0.1:53

** server can't find registry-1.docker.io: SERVFAIL
```

(Salida de los eventos recortada a las líneas relevantes.)

**Causa:** el nodo `k3d-mini-nortelog-server-0` no conseguía resolver el
nombre `registry-1.docker.io` (`SERVFAIL`), así que no podía descargar la
imagen `v1.10.4`. El Pod que cayó en `agent-0` sí la descargó y arrancó. Una
comprobación posterior mostró que `agent-0` y `agent-1` resolvían el nombre
sin problema y solo `server-0` fallaba. No se ha investigado por qué ese
nodo concreto tiene el DNS roto.

**El servicio no se interrumpió:** durante los minutos del atasco, el Pod
antiguo `envios-746cff867d-qbrwk` siguió `1/1 Running`. Kubernetes no retira
el último Pod de la versión anterior hasta que los nuevos están listos, y
por eso la actualización progresiva no corta el servicio aunque falle.

**Solución:** cargar la imagen directamente en los nodos, sin depender de
Docker Hub:

```
$ k3d image import traefik/whoami:v1.10.4 --cluster mini-nortelog
[...]
ERRO[0002] failed to import images in node 'k3d-mini-nortelog-agent-0': [...]
[...]
INFO[0004] Successfully imported 1 image(s) into 1 cluster(s)

$ for n in server-0 agent-0 agent-1; do echo "== $n"; docker exec k3d-mini-nortelog-$n crictl images | grep whoami; done
== server-0
docker.io/traefik/whoami   v1.10.4   9943fa5dfa160   2.86MB
docker.io/traefik/whoami   v1.11.0   6fee7566e4273   3.04MB
== agent-0
docker.io/traefik/whoami   v1.10.4   9943fa5dfa160   2.86MB
docker.io/traefik/whoami   v1.11.0   6fee7566e4273   3.04MB
== agent-1
docker.io/traefik/whoami   v1.10.4   9943fa5dfa160   2.86MB
docker.io/traefik/whoami   v1.11.0   6fee7566e4273   3.04MB
```

El comando `k3d image import` imprimió mensajes `ERRO` por nodo, pero
`crictl` confirma que la imagen quedó cargada en los tres. Después, un Pod
nuevo arrancó con `v1.10.4` en `server-0` (el nodo sin DNS) porque la imagen
ya estaba en local, y la actualización terminó. La segunda ejecución de la
prueba, la que aparece arriba, ya fue limpia.

**Conclusión:** este problema es la razón de ser del objetivo `make images`:
importar las imágenes al clúster permite desplegar aunque los nodos no
lleguen a Docker Hub.

## Prueba 5: caída de un nodo

**Objetivo:** parar el nodo `k3d-mini-nortelog-agent-1` y observar qué sigue
respondiendo, qué se recupera solo y cuánto tarda, y volver a arrancarlo.

**Estado de partida.** El nodo `agent-1` aloja un Pod de `web`, uno de `envios`,
`adminer` y **Traefik** (una sola réplica), que es la entrada de las tres URLs.
`postgres` y su disco están en `server-0`. Para medir, un bucle consulta cada
2 segundos las tres URLs y guarda la hora y el código HTTP (`200` responde,
`000` no hay respuesta):

```bash
while true; do
  printf '%s ' "$(date +%T)"
  for h in web envios adminer; do
    printf '%s=%s ' $h "$(curl -s -o /dev/null -m 2 -w '%{http_code}' -H "Host: $h.nortelog.localhost" http://localhost:8080)"
  done
  echo
  sleep 2
done | tee /tmp/prueba5.txt
```

### Intento 1: nodo parado 41 segundos

```bash
date +%T
k3d node stop k3d-mini-nortelog-agent-1
date +%T
# ... unos segundos después ...
date +%T
k3d node start k3d-mini-nortelog-agent-1
date +%T
```

```
12:47:57        (node stop)
12:47:55 web=200 envios=200 adminer=200
12:47:58 web=000 envios=000 adminer=000
[...]
12:48:38        (node start)
12:48:51 web=000 envios=000 adminer=000
12:48:53 web=200 envios=200 adminer=200
```

Las tres URLs dejaron de responder **un segundo** después de parar el nodo y
volvieron unos 14 segundos después de arrancarlo. En total, unos 55 segundos
sin servicio. Los Pods se reiniciaron en su sitio (columna `RESTARTS`) en lugar
de recrearse en otro nodo: Kubernetes aún no había dado el nodo por perdido.

### Intento 2: nodo parado hasta que Kubernetes reacciona (sin recuperación)

La hora del `stop` no se imprimió; se deduce de que el último `200` fue a las
12:53:22 y el primer `000` a las 12:53:24.

```
12:53:22 web=200 envios=200 adminer=200
12:53:24 web=000 envios=000 adminer=000
[...]
13:05:25 web=000 envios=000 adminer=000
```

A los pocos minutos, `kubectl get nodes` mostraba el nodo parado en
`NotReady`, y los Pods de ese nodo seguían figurando como `Running`: es el
último estado que Kubernetes conoce, hasta que vence el plazo de tolerancia
(300 s, visible en las `Tolerations` de los Pods). Hacia las 12:59:10, unos
5 min 47 s después, los Pods se evictaron y se crearon otros en nodos vivos.
Los de `web`, `envios` y `adminer` arrancaron. **Traefik no**:

```
$ kubectl -n mini-nortelog get pods ... ; kubectl -n kube-system get pods -o wide
traefik-9bcdbbd9-pv482   0/1   ImagePullBackOff   0   3m21s   10.42.1.29   k3d-mini-nortelog-server-0
traefik-9bcdbbd9-vhkvz   1/1   Terminating        12 (13m ago)   5d22h   10.42.2.73   k3d-mini-nortelog-agent-1

$ kubectl -n kube-system describe pod traefik-9bcdbbd9-pv482 | tail -4
Warning  Failed  ...  Failed to pull image "rancher/mirrored-library-traefik:3.6.13": [...] dial tcp: lookup registry-1.docker.io: Try again
Warning  Failed  ...  Error: ImagePullBackOff
```

La causa fue que el nodo `server-0`, donde cayó el Pod nuevo, no podía
resolver nombres de dominio, mientras los otros dos nodos sí:

```
$ docker exec k3d-mini-nortelog-server-0 nslookup registry-1.docker.io
** server can't find registry-1.docker.io: SERVFAIL

$ docker exec k3d-mini-nortelog-server-0 tail -4 /etc/resolv.conf
# ExtServers: [...]  -> aparecía "NO EXTERNAL NAMESERVERS DEFINED"
$ docker exec k3d-mini-nortelog-agent-0 tail -4 /etc/resolv.conf
# ExtServers: [host(10.244.118.202)]
```

Sin DNS, ese nodo no podía descargar la imagen de Traefik (solo la tenía
`agent-1`, donde se instaló). **Las tres URLs siguieron en `000` más de
12 minutos.** Arrancar `agent-1` hacia las 13:07:40 (hora deducida) no lo
arregló: el Pod atascado estaba en `server-0`, no en `agent-1`. Se intentó
descargar la imagen en el equipo para importarla a los nodos, pero la
descarga se cortó y no llegó a hacerse la importación. El intento se cerró
**reiniciando el clúster**, tras lo cual el DNS de `server-0` funcionaba:

```
$ for n in server-0 agent-0 agent-1; do docker exec k3d-mini-nortelog-$n nslookup registry-1.docker.io | tail -3; done
== server-0
Name:	registry-1.docker.io
Address: 54.84.91.205
[...]
$ docker exec k3d-mini-nortelog-server-0 tail -4 /etc/resolv.conf
# ExtServers: [host(10.244.118.202)]
```

No se ha comprobado por qué `server-0` había quedado sin servidor DNS. Una
hipótesis, sin confirmar, es que Docker fija esa configuración al arrancar
cada contenedor y `server-0` arrancó en un momento en que el equipo no tenía
DNS. Como se reinició el clúster entero, solo se puede afirmar que
parar y arrancar el clúster lo resolvió.

### Intento 3: nodo parado hasta la recuperación automática (con DNS correcto)

```bash
k3d node stop k3d-mini-nortelog-agent-1   # hora deducida: ~13:53:02
# ... se espera sin intervenir ...
date +%T
k3d node start k3d-mini-nortelog-agent-1
date +%T
```

```
13:52:45 web=200 envios=200 adminer=200
13:52:48 web=200 envios=200 adminer=200
13:52:50 web=200 envios=200 adminer=200
13:53:03 web=000 envios=000 adminer=000
[...]
14:01:11 web=000 envios=000 adminer=000
14:01:13 web=000 envios=200 adminer=200
14:01:18 web=200 envios=200 adminer=200
[...]
14:01:26 web=200 envios=200 adminer=200
14:01:28 web=000 envios=200 adminer=200
14:01:33 web=200 envios=200 adminer=200
[...]
14:01:41 web=200 envios=200 adminer=200

14:03:12
INFO[0000] Starting node 'k3d-mini-nortelog-agent-1'
14:03:13
```

```
$ kubectl get nodes
NAME                         STATUS   ROLES           AGE   VERSION
k3d-mini-nortelog-agent-0    Ready    <none>          6d    v1.35.5+k3s1
k3d-mini-nortelog-agent-1    Ready    <none>          6d    v1.35.5+k3s1
k3d-mini-nortelog-server-0   Ready    control-plane   6d    v1.35.5+k3s1

$ kubectl -n mini-nortelog get pods -o wide
NAME                       READY   STATUS    RESTARTS      AGE     IP           NODE
adminer-88799547f-nqqfn    1/1     Running   0             4m32s   10.42.1.32   k3d-mini-nortelog-server-0
envios-746cff867d-6zwcn    1/1     Running   1 (14m ago)   87m     10.42.0.81   k3d-mini-nortelog-agent-0
envios-746cff867d-sjggg    1/1     Running   1 (14m ago)   64m     10.42.0.83   k3d-mini-nortelog-agent-0
envios-746cff867d-v56rc    1/1     Running   0             4m32s   10.42.1.33   k3d-mini-nortelog-server-0
postgres-8dc5866d4-db99s   1/1     Running   0             14m     10.42.1.30   k3d-mini-nortelog-server-0
web-86d76768d7-czf6s       1/1     Running   0             4m32s   10.42.1.35   k3d-mini-nortelog-server-0
web-86d76768d7-x5tnw       1/1     Running   4 (14m ago)   40h     10.42.0.82   k3d-mini-nortelog-agent-0

$ kubectl -n kube-system get pods -o wide | grep traefik
traefik-9bcdbbd9-8mp2c   1/1   Running   0   4m36s   10.42.1.34   k3d-mini-nortelog-server-0
[...]
```

### Resultado

| Servicio | Qué ocurrió | Tiempo |
|---|---|---|
| Entrada (Traefik) | Cayó con el nodo y se recreó en `server-0` | Corte de unos 8 min 10 s |
| `envios` | 2 de 3 Pods seguían vivos; sin entrada, no se podía llegar a ellos. Se recreó el tercero | Igual |
| `adminer` | Se recreó en `server-0` | Igual |
| `web` | Se recreó el Pod perdido; volvió 5 s después que las otras dos URLs | 8 min 15 s |
| `postgres` | No estaba en el nodo parado y no se vio afectado | Sin corte |

El corte tiene dos partes. Unos **5 min 38 s** se deben a que Kubernetes espera
unos 300 s antes de dar un nodo por perdido y evictar sus Pods (hora de
evicción deducida de la edad de los Pods nuevos, ~13:58:40). Los otros
**2 min 33 s** corresponden al Pod nuevo de Traefik hasta que respondió; no se
midió cuánto de ese tiempo fue descarga de la imagen. Al arrancar de nuevo
`agent-1`, **ningún Pod volvió a él**: Kubernetes no recoloca Pods en un nodo
que se reincorpora, y los Pods nuevos siguieron en `server-0`. El único Pod que
se reinició en `agent-1` fue `svclb-traefik`, que pertenece al nodo.

### Explicación y conclusiones

1. Parar `agent-1` cortó las **tres URLs a la vez**, aunque los Pods de `web` y
   `envios` tenían réplicas en otros nodos. Todas pasan por Traefik, que en
   este clúster tiene **una sola réplica** y estaba en ese nodo. Es un punto
   único de fallo.
2. Kubernetes recupera los Pods solo, pero **no de inmediato**: por defecto
   espera unos 300 s antes de evictarlos.
3. Que un Pod pueda arrancar en otro nodo depende de que ese nodo tenga la
   imagen o pueda descargarla. En el intento 2, un nodo sin DNS dejó a Traefik
   en `ImagePullBackOff` y el servicio no se recuperó. Esto es lo que justifica
   el objetivo `make images`: cargar las imágenes en el clúster evita depender
   de Docker Hub desde cada nodo. Falta probar que también funciona para la
   imagen de Traefik (`rancher/mirrored-library-traefik:3.6.13`), que no
   aparece en nuestros manifiestos porque la gestiona K3s.
4. Un solo `server` implica un solo plano de control: si cae ese nodo, el
   clúster no puede reaccionar. No se ha probado.

## Prueba 6: persistencia en tres niveles

**Objetivo:** comprobar si los datos de PostgreSQL sobreviven a tres
situaciones cada vez más destructivas, y explicar dónde se guardan realmente.

### Preparación: tabla de prueba

```bash
kubectl -n mini-nortelog exec -i deploy/postgres -- sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB"' << 'SQL'
CREATE TABLE envios (
  id serial PRIMARY KEY,
  destino text,
  estado text
);
INSERT INTO envios (destino, estado) VALUES
  ('Madrid', 'en reparto'),
  ('Bilbao', 'entregado'),
  ('Sevilla', 'en almacén');
SQL
kubectl -n mini-nortelog exec deploy/postgres -- sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "SELECT * FROM envios;"'
```

```
CREATE TABLE
INSERT 0 3
 id | destino |   estado   
----+---------+------------
  1 | Madrid  | en reparto
  2 | Bilbao  | entregado
  3 | Sevilla | en almacén
(3 rows)
```

### Dónde guarda los datos `local-path`

```bash
kubectl get pv -o yaml | grep -B1 -A4 "hostPath:\|local:"
docker exec k3d-mini-nortelog-server-0 ls /var/lib/rancher/k3s/storage
docker inspect k3d-mini-nortelog-server-0 --format '{{range .Mounts}}{{.Type}} {{.Destination}}{{"\n"}}{{end}}'
```

```
    local:
      path: /var/lib/rancher/k3s/storage/pvc-74006cc2-78ee-4a54-ba53-b622341e8877_mini-nortelog_postgres-data

pvc-74006cc2-78ee-4a54-ba53-b622341e8877_mini-nortelog_postgres-data

volume /var/lib/rancher/k3s
volume /var/log
volume /k3d/images
volume /var/lib/cni
volume /var/lib/kubelet
```

El disco del PVC es una **carpeta dentro del nodo** `server-0`, en
`/var/lib/rancher/k3s/storage/`. Esa ruta cae dentro de `/var/lib/rancher/k3s`,
que está montado como un **volumen de Docker** del contenedor del nodo. El
PV tiene además afinidad con ese nodo, por lo que PostgreSQL solo puede
ejecutarse en `server-0`.

### Nivel a) Borrar el Pod de PostgreSQL

```bash
kubectl -n mini-nortelog get pods -l app=postgres
kubectl -n mini-nortelog delete pod postgres-8dc5866d4-db99s
kubectl -n mini-nortelog rollout status deployment/postgres
kubectl -n mini-nortelog get pods -l app=postgres -o wide
kubectl -n mini-nortelog exec deploy/postgres -- sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "SELECT * FROM envios;"'
```

```
NAME                       READY   STATUS    RESTARTS      AGE
postgres-8dc5866d4-db99s   1/1     Running   1 (77m ago)   23h

pod "postgres-8dc5866d4-db99s" deleted from mini-nortelog namespace

Waiting for deployment "postgres" rollout to finish: 0 of 1 updated replicas are available...
deployment "postgres" successfully rolled out

NAME                       READY   STATUS    RESTARTS   AGE   IP           NODE
postgres-8dc5866d4-wfk76   1/1     Running   0          83s   10.42.1.42   k3d-mini-nortelog-server-0

 id | destino |   estado   
----+---------+------------
  1 | Madrid  | en reparto
  2 | Bilbao  | entregado
  3 | Sevilla | en almacén
(3 rows)
```

**Resultado:** los datos sobreviven.

**Explicación:** al borrar el Pod, el Deployment crea otro (`wfk76`), que
monta el mismo PVC. Los datos no están en el sistema de ficheros del Pod, sino
en la carpeta del PV dentro del nodo `server-0`, que el Pod nuevo vuelve a
montar. El Pod nuevo arrancó en el mismo nodo porque el PV está atado a él.

### Nivel b) `make stop` y `make start`

Antes de parar se anotó el volumen de Docker que guarda `/var/lib/rancher/k3s`
en el nodo `server-0`:

```bash
docker inspect k3d-mini-nortelog-server-0 --format '{{range .Mounts}}{{.Name}}  {{.Destination}}{{"\n"}}{{end}}'
make stop
make start
kubectl get nodes
kubectl -n mini-nortelog get pods -o wide
kubectl -n mini-nortelog exec deploy/postgres -- sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "SELECT * FROM envios;"'
docker inspect k3d-mini-nortelog-server-0 --format '{{range .Mounts}}{{.Name}}  {{.Destination}}{{"\n"}}{{end}}'
```

```
$ docker inspect ... (antes)
k3d-mini-nortelog-images  /k3d/images
d556d408...  /var/lib/cni
77b96053...  /var/lib/kubelet
f5c636b27b215583273cd25095f770680f821028d724fc78eac5f6dfdc857b1f  /var/lib/rancher/k3s
650a86a9...  /var/log

$ make stop
k3d cluster stop mini-nortelog
INFO[0015] Stopped cluster 'mini-nortelog'

$ make start
k3d cluster start mini-nortelog
[...]
INFO[0027] Started cluster 'mini-nortelog'

$ kubectl get nodes
NAME                         STATUS   ROLES           AGE     VERSION
k3d-mini-nortelog-agent-0    Ready    <none>          6d23h   v1.35.5+k3s1
k3d-mini-nortelog-agent-1    Ready    <none>          6d23h   v1.35.5+k3s1
k3d-mini-nortelog-server-0   Ready    control-plane   6d23h   v1.35.5+k3s1

$ kubectl -n mini-nortelog get pods -o wide
[...]
postgres-8dc5866d4-929kf   1/1     Running   0   2m40s   10.42.1.43   k3d-mini-nortelog-server-0
[...]

 id | destino |   estado   
----+---------+------------
  1 | Madrid  | en reparto
  2 | Bilbao  | entregado
  3 | Sevilla | en almacén
(3 rows)

$ docker inspect ... (después)
[...]
f5c636b27b215583273cd25095f770680f821028d724fc78eac5f6dfdc857b1f  /var/lib/rancher/k3s
[...]
```

**Resultado:** los datos sobreviven.

**Explicación:** `make stop` (`k3d cluster stop`) para los contenedores de los
nodos pero **no los borra**. Su volumen de Docker `/var/lib/rancher/k3s`, que
contiene la carpeta del PVC, sigue siendo el mismo antes y después (mismo
nombre, `f5c636b2...`). Al arrancar, el nodo vuelve a montarlo y
PostgreSQL encuentra sus datos. El Pod de PostgreSQL que responde después
(`929kf`) no es el de antes (`wfk76`); no se ha comprobado por qué se recreó,
pero usa el mismo PVC y por eso ve los mismos datos.

### Nivel c) `make destroy` y recrear el clúster

Antes de destruir se guardó la lista de volúmenes de Docker (69), los volúmenes
de cada nodo y el PVC/PV actuales:

```bash
docker volume ls -q | sort > /tmp/volumenes-antes.txt
for n in server-0 agent-0 agent-1; do
  echo "== $n"
  docker inspect k3d-mini-nortelog-$n --format '{{range .Mounts}}{{.Name}}  {{.Destination}}{{"\n"}}{{end}}'
done
kubectl -n mini-nortelog get pvc
kubectl get pv
make destroy
docker volume ls -q | sort > /tmp/volumenes-despues.txt
diff /tmp/volumenes-antes.txt /tmp/volumenes-despues.txt
time make cluster secret deploy test
kubectl -n mini-nortelog get pods -o wide
kubectl -n mini-nortelog get pvc
kubectl get pv
kubectl -n mini-nortelog exec deploy/postgres -- sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "SELECT * FROM envios;"'
```

```
== server-0
k3d-mini-nortelog-images  /k3d/images
d556d408...  /var/lib/cni
77b96053...  /var/lib/kubelet
f5c636b27b215583273cd25095f770680f821028d724fc78eac5f6dfdc857b1f  /var/lib/rancher/k3s
650a86a9...  /var/log
[... agent-0 y agent-1 con 4 volúmenes anónimos cada uno ...]

NAME            STATUS   VOLUME                                     CAPACITY   ACCESS MODES   STORAGECLASS   AGE
postgres-data   Bound    pvc-74006cc2-78ee-4a54-ba53-b622341e8877   1Gi        RWO            local-path     2d2h
NAME                                       CAPACITY   ACCESS MODES   RECLAIM POLICY   STATUS   CLAIM
pvc-74006cc2-78ee-4a54-ba53-b622341e8877   1Gi        RWO            Delete           Bound    mini-nortelog/postgres-data

$ make destroy
INFO[0000] Deleting cluster 'mini-nortelog'
INFO[0004] Deleting cluster network 'k3d-mini-nortelog'
INFO[0004] Deleting 1 attached volumes...
INFO[0004] Successfully deleted cluster mini-nortelog!

$ diff /tmp/volumenes-antes.txt /tmp/volumenes-despues.txt
3,5d2
< 20c770043ed89c168d8460777d5275f9d4d5bb50efaa52a1e974b4a4dc633771
< 3a88b695b5c1ce4f97e0121a38c8d7b1aff5bf5264588bcab32bb4b3bf7c87e3
< 3df93ed9519892220922c9e2d7ad0e3c287466675741dfdfc956e31285fc6650
9d5
< 59b436479a310a6b554ed36902bcde9f8625d84ae299f745d8a436385b856d39
12d7
< 650a86a9568946ece2732f05db454f6f22ee4bac59f1f5a78609d9aa8bd37767
14,15d8
< 77b960532185da8343f8842b2d8ce0cb8c4d2c39d6b1a47d7a80087eca43f0c5
< 78160267276ba99600ed2fc78183ceb3a9fa1071d440188ee19f000578a78988
21d13
< 941a5cb91b9bf3b2b28c7b5d3c24dbaa8ff59be0de0ab03473c30ba59ba5245d
31,32d22
< d556d408030489e79b817689a03163e116ce4d389c96fa357301c65b2d7e069c
< d65b662a1313ca8a098e3f886532cb844b7276ce79b6a34452c2fcd77f7c42ef
35d24
< e4803adf331aeaf4a4c0ae33e72c090fb849fcb4f0a81a36de0b5203660922a2
38d26
< f5c636b27b215583273cd25095f770680f821028d724fc78eac5f6dfdc857b1f
44d31
< k3d-mini-nortelog-images

$ time make cluster secret deploy test
[...]
Cluster 'mini-nortelog' created successfully!
namespace/mini-nortelog created
secret/postgres-credentials created
[...]
deployment.apps/postgres created
[...]
OK  web.nortelog.localhost
OK  envios.nortelog.localhost
OK  adminer.nortelog.localhost
make cluster secret deploy test  1,76s user 0,64s system 4% cpu 59,189 total

$ kubectl -n mini-nortelog get pods -o wide
postgres-8dc5866d4-hndss   1/1   Running   0   44s   10.42.2.6   k3d-mini-nortelog-agent-1
[...]

$ kubectl -n mini-nortelog get pvc
NAME            STATUS   VOLUME                                     CAPACITY   ACCESS MODES   STORAGECLASS
postgres-data   Bound    pvc-aa7dd2d0-ccfa-4596-a254-e05b3e178f57   1Gi        RWO            local-path

$ kubectl -n mini-nortelog exec deploy/postgres -- sh -c '... SELECT * FROM envios;'
ERROR:  relation "envios" does not exist
LINE 1: SELECT * FROM envios;
```

**Resultado:** los datos **no** sobreviven.

**Explicación:** al destruir el clúster se borran los contenedores de los nodos
y, con ellos, sus 12 volúmenes anónimos de Docker (4 por nodo), además del
volumen de imágenes. El `diff` muestra que entre ellos está
`f5c636b2...`, el volumen de `server-0` que contenía la carpeta del PVC. El log
de k3d solo menciona un volumen asociado, así que no se ha comprobado qué
mecanismo elimina los anónimos; lo observado es que desaparecen. El
resto de volúmenes del equipo (56) no se tocaron. El clúster nuevo crea un PV
distinto (`pvc-aa7dd2d0-...` en vez de `pvc-74006cc2-...`) con una carpeta
vacía, y PostgreSQL arranca con una base de datos nueva. Además, la política
de reclamación del PV es `Delete`, así que borrar solo el PVC también
eliminaría los datos (no se ha probado). El Pod de PostgreSQL quedó ahora en
`agent-1` y no en `server-0`, porque `local-path` crea el disco en el nodo
donde arranca por primera vez el Pod que lo usa.

### Conclusión de la prueba 6

| Nivel | Qué se destruye | ¿Sobreviven los datos? |
|---|---|---|
| a) Borrar el Pod | Solo el Pod | Sí |
| b) `make stop` / `make start` | Nada; los nodos se paran y vuelven | Sí |
| c) `make destroy` | Contenedores de los nodos y sus volúmenes | **No** |

Respuesta a la pista del enunciado: con `local-path` los datos viven en una
carpeta **dentro del nodo**, y como los nodos son contenedores de Docker, esa
carpeta está en un volumen del contenedor. Sobrevive mientras el contenedor del
nodo exista, y desaparece con él. No hay replicación ni almacenamiento externo
al clúster. Para conservar los datos tras destruir el clúster haría falta un
mecanismo ajeno a él: una copia de seguridad (`pg_dump`) o una carpeta del
equipo montada en los nodos. No se ha implementado ninguna de las dos.

## Prueba 7: reconstrucción total

Desde un clúster borrado hasta las tres URLs funcionando: **59,189 s** con
`time make cluster secret deploy test`, sin importar imágenes antes (`make
images` no se había ejecutado) y con el DNS de los nodos funcionando.
