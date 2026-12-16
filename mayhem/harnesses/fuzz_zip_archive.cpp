// libFuzzer harness: Nabla ZIP/GZIP archive loader (src/nbl/system/CArchiveLoaderZip.cpp) —
// EOCD / central / local header parsing, extra fields, deflate/bzip2 decompression.
#include "archive_common.h"
#include "nbl/system/CArchiveLoaderZip.h"

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
	// stateless: a fresh loader (null logger) per input
	// owned by a smart pointer, as ISystem does (src/nbl/system/ISystem.cpp:20): a stack object would
	// be destroyed with ReferenceCounter==1, which trips ~IReferenceCounted's _NBL_DEBUG trap
	auto loader = nbl::core::make_smart_refctd_ptr<nbl::system::CArchiveLoaderZip>(nullptr);
	volatile uint64_t d = nbl_mayhem::walkArchive(*loader, data, size, "input.zip", nullptr);
	(void)d;
	return 0;
}
