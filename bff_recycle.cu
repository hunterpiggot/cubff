// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

// bff_noheads with fuel that is charged on use and can be recycled between the
// two copy commands (experiment E017). With --use_fuel off this must behave
// exactly like bff_noheads.

#define BFF_FUEL
#define BFF_USE_FUEL
#include "bff.inc.h"

namespace {

const char *Bff::name() { return "bff_recycle"; }

}  // namespace
