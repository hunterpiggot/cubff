// Lock-and-key BFF (E007): a write into the partner needs the key within 3
// bits of the partner lock. See bff_lock.inc.h.
#define BFF_LOCK_K 3
#define BFF_LOCK_NAME "bff_lock3"
#include "bff_lock.inc.h"
