CLUSTER := mini-nortelog
NAMESPACE := mini-nortelog
ENV_FILE ?= .env

.PHONY: cluster secret stop start destroy

cluster: ## Crea el clúster desde k3d/cluster.yaml
	k3d cluster create --config k3d/cluster.yaml

secret: ## Crea el Secret de PostgreSQL a partir del .env
	kubectl apply -f k8s/namespace.yaml
	kubectl create secret generic postgres-credentials \
		--namespace $(NAMESPACE) --from-env-file=$(ENV_FILE) \
		--dry-run=client -o yaml \
		| kubectl label --local -f - app=postgres part-of=mini-nortelog -o yaml \
		| kubectl apply -f -

stop: ## Para el clúster sin borrarlo
	k3d cluster stop $(CLUSTER)

start: ## Arranca el clúster parado
	k3d cluster start $(CLUSTER)

destroy: ## Borra el clúster
	k3d cluster delete $(CLUSTER)
