// Lock-and-key BFF (E007): a write into the partner needs the key within 8
// bits of the partner lock. See bff_lock.inc.h.
#define BFF_LOCK_K 8
#define BFF_LOCK_NAME "bff_lock8"
#include "bff_lock.inc.h"
