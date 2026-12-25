/* tools/facts.c — the SL 3's facts for the shell tools, from plugin/SL3Models.h (tools/facts.inc.c says which): make facts
   writes tools/facts.sh with it. */
#include "SL3Models.h"
#define FACTS_VID    SL3_VID
#define FACTS_MODELS "plugin/SL3Models.h"
#include "facts.inc.c"

int main(void) { return facts_print(stdout, kRaneModels, RANE_NMODELS, FACTS_VID, FACTS_MODELS); }
