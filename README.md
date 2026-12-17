# mini-nortelog-k8s

[![CI](https://github.com/GonAHturnip/mini-nortelog-k8s/actions/workflows/ci.yml/badge.svg)](https://github.com/GonAHturnip/mini-nortelog-k8s/actions/workflows/ci.yml)

Versión reducida de los servicios de una empresa ficticia (NorteLog) desplegada
en un clúster local de Kubernetes creado con k3d: web corporativa, seguimiento
de envíos, base de datos PostgreSQL con datos persistentes, Adminer y acceso
por navegador con Traefik. Cualquiera con Docker, k3d y kubectl puede
levantarlo con unos pocos comandos.

**Summary (EN):** a small Kubernetes project running on a local k3d cluster
(1 server, 2 agents). It deploys a static web (nginx), a shipment-tracking
service (traefik/whoami, 3 replicas), PostgreSQL with a persistent volume and
Adminer, all exposed through Traefik. The cluster, manifests, Makefile and a
GitHub Actions pipeline are in the repo, so the environment is reproducible.

## Arquitectura

**Nivel 1: por fuera del clúster.** Los nodos de k3d son contenedores de
Docker en el equipo. El puerto 8080 del equipo llega al balanceador de k3d.

```mermaid
flowchart TB
  nav["Navegador<br/>web, envios y adminer .nortelog.localhost:8080"]
  subgraph host["Equipo con Docker"]
    subgraph net["Red Docker k3d-mini-nortelog"]
      lb["serverlb<br/>puerto 8080 del equipo a puerto 80"]
      s0["server-0<br/>plano de control"]
      a0["agent-0"]
      a1["agent-1"]
    end
  end
  nav --> lb
  lb --> s0
  lb --> a0
  lb --> a1
```

**Nivel 2: dentro del clúster.** Traefik (Ingress de K3s) recibe la petición y,
según el nombre de host, la envía al Service correspondiente.

```mermaid
flowchart LR
  user["Petición HTTP con Host"] --> traefik["Traefik, Ingress de K3s"]
  subgraph ns["namespace mini-nortelog"]
    ing["Ingress nortelog<br/>3 nombres de host"]
    svcweb["Service web"] --> depweb["Deployment web<br/>2 Pods nginx"]
    svcenv["Service envios"] --> depenv["Deployment envios<br/>3 Pods whoami"]
    svcadm["Service adminer"] --> depadm["Deployment adminer<br/>1 Pod"]
    svcpg["Service postgres"] --> deppg["Deployment postgres<br/>1 Pod"]
    cm["ConfigMap web-html"] -.-> depweb
    sec["Secret postgres-credentials"] -.-> deppg
    pvc["PVC postgres-data<br/>1 GiB, local-path"] -.-> deppg
    depadm --> svcpg
  end
  traefik --> ing
  ing --> svcweb
  ing --> svcenv
  ing --> svcadm
```

URLs finales:

- Web: http://web.nortelog.localhost:8080
- Envíos: http://envios.nortelog.localhost:8080
- Adminer: http://adminer.nortelog.localhost:8080

Los navegadores resuelven cualquier nombre terminado en `.localhost` al propio
equipo, por lo que no hace falta tocar ningún fichero de hosts.

## Tecnologías

| Herramienta | Para qué se usa |
|---|---|
| k3d | Crea el clúster ejecutando los nodos de K3s como contenedores de Docker |
| K3s (v1.35.5-k3s1) | Distribución ligera de Kubernetes |
| Kubernetes y Kustomize | Despliegue declarativo de los manifiestos (`kubectl apply -k`) |
| Traefik | Ingress que trae K3s: enruta cada nombre de host a su Service |
| nginx 1.28.3-alpine | Servidor de la web corporativa |
| traefik/whoami v1.11.0 | Simula el seguimiento de envíos: responde con el nombre del Pod |
| PostgreSQL 18.3-alpine | Base de datos con almacenamiento persistente |
| Adminer 5.5.0 | Administración web de la base de datos |
| Make | Automatiza el ciclo de vida del clúster |
| GitHub Actions | Valida los YAML y despliega todo en un clúster k3d limpio |
| yamllint, kubeconform, gitleaks | Sintaxis YAML, validez de los manifiestos y búsqueda de secretos |

## Requisitos previos

Probado en **Fedora** con estas versiones:

| Herramienta | Versión |
|---|---|
| Docker | 29.7.2 |
| k3d | v5.9.0 |
| kubectl (cliente) | v1.37.1 |
| GNU Make | 4.4.1 |

- No se ha probado en WSL2 con Ubuntu.
- Memoria: con todo desplegado y sin carga, los cuatro contenedores del clúster
  usaron unos **1,1 GiB** en total (medido con `docker stats` en un único
  momento; el equipo de pruebas tiene 31 GiB). No se ha probado en equipos con
  menos memoria.
- El equipo necesita acceso a Docker Hub para descargar las imágenes.
- `make images` usa `docker save --platform`, que depende de la versión de
  Docker (probado con 29.7.2).
- La versión de kubectl está dos versiones menores por encima de la de K3s
  (el soporte oficial es de una); no ha dado problemas en las pruebas.

## Cómo levantarlo

```bash
git clone https://github.com/GonAHturnip/mini-nortelog-k8s.git
cd mini-nortelog-k8s
cp .env.example .env
make cluster images secret deploy test
```

Se pueden cambiar las credenciales editando `.env` antes de `make secret`.
`make test` comprueba las tres URLs y debe imprimir tres líneas `OK`.
Reconstruir todo desde un clúster borrado tardó entre 59 y 65 segundos.

El orden importa: `images` va después de `cluster` (necesita que exista) y
antes de `deploy` (para que los Pods encuentren las imágenes en los nodos).
Sin `make images` también funciona (`make cluster secret deploy test`), pero
cada nodo descarga entonces sus imágenes de Docker Hub.

| Objetivo | Qué hace |
|---|---|
| `make cluster` | Crea el clúster desde `k3d/cluster.yaml` |
| `make images` | Descarga las imágenes y las importa a todos los nodos |
| `make secret` | Crea el Secret de PostgreSQL a partir del `.env` |
| `make deploy` | Aplica los manifiestos y espera a que estén listos |
| `make test` | Comprueba que las 3 URLs responden |
| `make stop` / `make start` | Paran y arrancan el clúster sin borrarlo |
| `make destroy` | Borra el clúster (y los datos de PostgreSQL) |

Pasos detallados y solución de problemas en el
[runbook](runbooks/RB-01-despliegue-desde-cero.md).

## Estructura del repositorio

```
mini-nortelog-k8s/
├── README.md
├── LICENSE                  # MIT
├── .gitignore               # .env y kubeconfig
├── .env.example             # plantilla de credenciales
├── .yamllint.yml            # reglas de yamllint
├── Makefile
├── k3d/
│   └── cluster.yaml         # definición del clúster
├── k8s/
│   ├── kustomization.yaml
│   ├── namespace.yaml
│   ├── ingress.yaml
│   ├── web/                 # configmap, deployment, service
│   ├── envios/              # deployment, service
│   ├── postgres/            # pvc, deployment, service (el Secret NO)
│   └── adminer/             # deployment, service
├── docs/
│   ├── pruebas.md           # pruebas con comandos y salidas
│   └── adr/
│       └── 001-k3d.md       # por qué k3d
├── runbooks/
│   └── RB-01-despliegue-desde-cero.md
└── .github/workflows/
    └── ci.yml               # pipeline: validar y desplegar
```

## Pruebas realizadas

Cada prueba, con sus comandos y salidas reales, está en
[docs/pruebas.md](docs/pruebas.md).

| Prueba | Resultado |
|---|---|
| 1. Autorreparación | Al borrar un Pod de la web, el Deployment creó otro en menos de 8 s |
| 2. Reparto de carga | 12 peticiones a Envíos: 4 para cada uno de los 3 Pods |
| 3. Escalado | Envíos pasó de 3 a 5 réplicas y bajó a 2 |
| 4. Actualización y vuelta atrás | `v1.11.0` a `v1.10.4` y vuelta con `rollout undo`. Un nodo sin DNS dejó el primer intento atascado |
| 5. Caída de un nodo | Parar `agent-1` cortó las tres URLs, porque Traefik tiene una réplica y estaba ahí. Con DNS correcto se recuperó solo tras unos 8 min |
| 6. Persistencia | Los datos sobreviven al borrar el Pod y a `make stop`/`make start`; **no** sobreviven a `make destroy` |
| 7. Reconstrucción total | Entre 59 y 65 s de clúster borrado a las 3 URLs funcionando |

## Limitaciones

Este proyecto es de aprendizaje y no es de producción:

- **k3d:** los nodos son contenedores del mismo equipo. Si el equipo cae, cae
  todo, y una caída de nodo es simulada, no un fallo real de hardware o de red.
- **Un solo `server`:** si cae el plano de control, el clúster no puede
  reaccionar. No se ha probado.
- **Traefik con una réplica:** es un punto único de fallo; la Prueba 5 cortó las
  tres URLs. Kubernetes tarda unos 300 s en dar un nodo por perdido.
- **`local-path`:** los datos de PostgreSQL viven en una carpeta del nodo
  donde arrancó el Pod, sin replicación, y desaparecen con `make destroy`. No
  hay copias de seguridad.
- **PostgreSQL con una réplica** y estrategia `Recreate`: no hay alta
  disponibilidad.
- **Seguridad:** el tráfico es HTTP, sin TLS. Los Secrets de Kubernetes van
  codificados en base64, no cifrados. El CI usa las credenciales de ejemplo de
  `.env.example`.
- **Dependencia de la red de los nodos:** un nodo sin DNS no puede descargar
  imágenes (Prueba 5). `make images` lo evita, pero la versión de la imagen de
  Traefik va fijada a mano y depende de la versión de K3s.
- Las imágenes se fijan por etiqueta de versión, no por digest.

## Lo que he aprendido

- Kubernetes recrea Pods y repara solo, pero depende de cosas que no controla:
  que el nodo tenga la imagen y llegue a la red.
- Hay que comprobar el resultado real y no fiarse del mensaje final: `make
  images` decía que había importado las imágenes cuando no era así.
- Con `local-path` los datos están atados al nodo; los Pods son desechables,
  los datos no.
- Un servicio sin réplicas, como Traefik aquí, es un punto único de fallo.
- Documentar las incidencias con sus salidas ayuda más que una prueba perfecta.

Qué mejoraría: dos o más réplicas de Traefik repartidas entre nodos, copias de
seguridad con `pg_dump`, un StatefulSet para PostgreSQL, TLS y un clúster con
más de un `server`.

## Autor y licencia

Gonzalo Arauz Hernandez ([@GonAHturnip](https://github.com/GonAHturnip)).
Licencia [MIT](LICENSE).

Es un **proyecto formativo** realizado con una empresa ficticia (NorteLog),
dentro del ciclo ASIR. Ningún dato ni servicio corresponde a una empresa real.
