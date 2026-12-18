// newlib advertises the CPU-count query, but libnx has no sysconf implementation.
// Leave Xvid's optional CPU query disabled on Switch.
#include <unistd.h>
#undef _SC_NPROCESSORS_CONF
