CLUSTER := mini-nortelog
NAMESPACE := mini-nortelog
ENV_FILE ?= .env
PLATFORM ?= linux/$(shell docker version -f '{{.Server.Arch}}')
# Imagen de Traefik que incluye la versión de K3s fijada en k3d/cluster.yaml
TRAEFIK_IMAGE := rancher/mirrored-library-traefik:3.6.13
IMAGES := $(shell grep -rhE '^\s+image:' k8s | awk '{print $$2}' | sort -u) $(TRAEFIK_IMAGE)

.PHONY: cluster secret deploy test images stop start destroy

cluster: ## Crea el clúster desde k3d/cluster.yaml
	k3d cluster create --config k3d/cluster.yaml

secret: ## Crea el Secret de PostgreSQL a partir del .env
	kubectl apply -f k8s/namespace.yaml
	kubectl create secret generic postgres-credentials \
		--namespace $(NAMESPACE) --from-env-file=$(ENV_FILE) \
		--dry-run=client -o yaml \
		| kubectl label --local -f - app=postgres part-of=mini-nortelog -o yaml \
		| kubectl apply -f -

deploy: ## Despliega todo y espera a que esté listo
	kubectl apply -k k8s
	kubectl wait --for=condition=available deployment --all \
		--namespace $(NAMESPACE) --timeout=180s

test: ## Comprueba que las 3 URLs responden
	@for h in web envios adminer; do \
		curl -fsS -o /dev/null --retry 10 --retry-delay 2 --retry-all-errors \
			-H "Host: $$h.nortelog.localhost" http://localhost:8080 \
			&& echo "OK  $$h.nortelog.localhost" || exit 1; \
	done

images: ## Descarga las imágenes y las importa a todos los nodos
	@for i in $(IMAGES); do docker pull --platform $(PLATFORM) $$i || exit 1; done
	docker save --platform $(PLATFORM) $(IMAGES) -o /tmp/$(CLUSTER)-images.tar
	k3d image import /tmp/$(CLUSTER)-images.tar --cluster $(CLUSTER)
	@rm -f /tmp/$(CLUSTER)-images.tar

stop: ## Para el clúster sin borrarlo
	k3d cluster stop $(CLUSTER)

start: ## Arranca el clúster parado
	k3d cluster start $(CLUSTER)

destroy: ## Borra el clúster
	k3d cluster delete $(CLUSTER)
