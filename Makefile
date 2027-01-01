INVENTORY ?= inventories/example/hosts.yml
VAULT_ARGS ?= --ask-vault-pass
PLAYBOOK_ARGS ?=

.PHONY: help deps lint syntax site upgrade reset

help:
	@echo "make deps     Install required Ansible collections"
	@echo "make lint     Run yamllint and ansible-lint"
	@echo "make syntax   Syntax-check all playbooks"
	@echo "make site     Deploy RKE2 and Rancher"
	@echo "make upgrade  Rolling upgrade to the pinned versions"
	@echo "make reset    Uninstall RKE2 (asks for confirmation)"

deps:
	ansible-galaxy collection install -r requirements.yml

lint:
	yamllint .
	ansible-lint

syntax:
	ansible-playbook -i $(INVENTORY) site.yml --syntax-check
	ansible-playbook -i $(INVENTORY) upgrade.yml --syntax-check
	ansible-playbook -i $(INVENTORY) reset.yml --syntax-check

site:
	ansible-playbook -i $(INVENTORY) site.yml $(VAULT_ARGS) $(PLAYBOOK_ARGS)

upgrade:
	ansible-playbook -i $(INVENTORY) upgrade.yml $(VAULT_ARGS) $(PLAYBOOK_ARGS)

reset:
	ansible-playbook -i $(INVENTORY) reset.yml -e rke2_reset_confirm=true $(PLAYBOOK_ARGS)
