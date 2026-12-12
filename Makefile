# Variables
COMPOSE_FILE = srcs/docker-compose.yml
DATA_DIR = /home/$(USER)/data

SECRETS_DIR = secrets

.PHONY: all build up down clean fclean re secrets

all: build up

# Create any missing (or empty) secret file with random passwords.
# Existing secrets are never overwritten.
secrets:
	@mkdir -p $(SECRETS_DIR)
	@for f in db_root_password db_password; do \
		if [ ! -s $(SECRETS_DIR)/$$f.txt ]; then \
			head -c 18 /dev/urandom | base64 | tr -d '/+=' > $(SECRETS_DIR)/$$f.txt; \
			chmod 600 $(SECRETS_DIR)/$$f.txt; \
			echo "Generated $(SECRETS_DIR)/$$f.txt"; \
		fi; \
	done
	@if [ ! -s $(SECRETS_DIR)/credentials.txt ]; then \
		echo "WP_ADMIN_PASSWORD=$$(head -c 18 /dev/urandom | base64 | tr -d '/+=')" > $(SECRETS_DIR)/credentials.txt; \
		echo "WP_USER_PASSWORD=$$(head -c 18 /dev/urandom | base64 | tr -d '/+=')" >> $(SECRETS_DIR)/credentials.txt; \
		chmod 600 $(SECRETS_DIR)/credentials.txt; \
		echo "Generated $(SECRETS_DIR)/credentials.txt"; \
	fi

# Create data directories
$(DATA_DIR)/mariadb:
	mkdir -p $(DATA_DIR)/mariadb

$(DATA_DIR)/wordpress:
	mkdir -p $(DATA_DIR)/wordpress

# Build images
build: secrets $(DATA_DIR)/mariadb $(DATA_DIR)/wordpress
	docker compose -f $(COMPOSE_FILE) build

# Start services
up: secrets $(DATA_DIR)/mariadb $(DATA_DIR)/wordpress
	docker compose -f $(COMPOSE_FILE) up -d

# Stop services
down:
	docker compose -f $(COMPOSE_FILE) down

# Clean containers and images
clean:
	docker compose -f $(COMPOSE_FILE) down
	docker system prune -af

# Full clean including volumes
fclean: clean
	docker volume prune -f
	sudo rm -rf $(DATA_DIR)

# Rebuild everything
re: fclean all
