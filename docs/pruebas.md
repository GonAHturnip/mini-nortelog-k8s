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
