CLUSTER := mini-nortelog
NAMESPACE := mini-nortelog
ENV_FILE ?= .env
IMAGES := $(shell grep -rhE '^\s+image:' k8s | awk '{print $$2}' | sort -u)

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

images: ## Descarga las imágenes y las importa al clúster
	@for i in $(IMAGES); do docker pull $$i; done
	k3d image import $(IMAGES) --cluster $(CLUSTER)

stop: ## Para el clúster sin borrarlo
	k3d cluster stop $(CLUSTER)

start: ## Arranca el clúster parado
	k3d cluster start $(CLUSTER)

destroy: ## Borra el clúster
	k3d cluster delete $(CLUSTER)
