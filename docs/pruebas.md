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
