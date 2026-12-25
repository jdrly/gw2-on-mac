# Linux tests only. build.sh builds the Mac's helper.
#   make -j8 test        fast limits, a few seconds
#   make -j8 test-real   the real 15 s, 5 s and 30 s limits, side by side
#   make -j8 test-asan   the fast tests again under ASan and UBSan, in their own folder
CXX ?= g++
B ?= build-test
SAN ?=
# Hashes of the made-up header in test_probe_linux.cpp, LF and CRLF. The runner checks them.
FIXTURE := -DSEALED_SHA='"e4d48d99affcd57ecdd5d1c411a142d1f4d06fe0d1f256f9798dd0cad18060bc"' -DSHIPPED_SHA='"f03a891f25f4e8fc281f41350cdd28415e8964e733df335758ee4917cbe33b8b"'
FLAGS := -std=c++17 -O1 -g -Wall -Wextra -Werror $(FIXTURE) -DPROBE_TEST $(SAN)
BINS := $(B)/probe $(B)/probe_real_times $(B)/probe_preflight $(B)/libfake.so $(B)/libfake_nofree.so $(B)/test_probe_linux

.PHONY: test test-real real-ticket real-hold real-watchdog test-asan clean
test: $(BINS)
	$(B)/test_probe_linux
test-real: real-ticket real-hold real-watchdog
real-ticket real-hold real-watchdog: $(BINS)
	$(B)/test_probe_linux --$@
test-asan:
	$(MAKE) test B=build-asan SAN="-fsanitize=address,undefined -fno-sanitize-recover=all"

$(B):
	mkdir -p $@
$(B)/probe: gw2-steam-probe.cpp steam_common.h | $(B)
	$(CXX) $(FLAGS) -DPROBE_FAST $< -o $@ -ldl -pthread
$(B)/probe_real_times: gw2-steam-probe.cpp steam_common.h | $(B)
	$(CXX) $(FLAGS) $< -o $@ -ldl -pthread
$(B)/probe_preflight: gw2-steam-probe.cpp steam_common.h | $(B)
	$(CXX) $(FLAGS) -DPROBE_FAST -DGW2_PROBE_PREFLIGHT_ONLY=1 $< -o $@ -ldl -pthread
$(B)/libfake.so: test_probe_linux.cpp | $(B)
	$(CXX) -std=c++17 -O1 -Wall -Wextra -Werror -Wno-cast-function-type -shared -fPIC -DBUILD_FAKE_LIB $< -o $@
$(B)/libfake_nofree.so: test_probe_linux.cpp | $(B)
	$(CXX) -std=c++17 -O1 -Wall -Wextra -Werror -Wno-cast-function-type -shared -fPIC -DBUILD_FAKE_LIB -DFAKE_NO_FREE $< -o $@
$(B)/test_probe_linux: test_probe_linux.cpp steam_common.h | $(B)
	$(CXX) $(FLAGS) $< -o $@ -ldl
clean:
	rm -rf build-test build-asan
