# The shader extractor's tests, on Linux and macOS, on a program and an archive the test makes up
#   make -j2 -C src/helpers/test         both of these
#   make -C src/helpers/test test-asan   under ASan and UBSan
#   make -C src/helpers/test test-tsan   its threads under TSan
CC ?= cc
B ?= build-test
FLAGS := -std=gnu11 -O1 -g -Wall -Wextra -Werror -pthread -fno-sanitize-recover=all
ASAN := -fsanitize=address,undefined
TSAN := -fsanitize=thread

.PHONY: test test-asan test-tsan clean
test: test-asan test-tsan
test-asan test-tsan: test-%: $(B)/tests-% $(B)/extract-%
	$(B)/tests-$* $(B)/extract-$*
$(B)/tests-asan $(B)/extract-asan: SAN := $(ASAN)
$(B)/tests-tsan $(B)/extract-tsan: SAN := $(TSAN)
$(B)/tests-%: test-shader-extract.c ../gw2-shader-extract.c | $(B)
	$(CC) $(FLAGS) $(SAN) $< -o $@ -lsqlite3
$(B)/extract-%: ../gw2-shader-extract.c | $(B)
	$(CC) $(FLAGS) $(SAN) $< -o $@ -lsqlite3
$(B):
	mkdir -p $@
clean:
	rm -rf $(B)
