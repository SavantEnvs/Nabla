// libFuzzer harness: Nabla TAR archive loader (src/nbl/system/CArchiveLoaderTar.cpp) —
// ustar header parsing, checksum sniffing, octal sizes, entry offsets and the entry list.
//
// Entries are listed but not opened: in upstream, CArchiveLoaderTar::CArchive::getFileBuffer calls the
// NON-const IFile::getMappedPointer(), which returns nullptr unless the archive file was created with
// ECF_WRITE, and ISystem::openFileArchive opens archives ECF_READ|ECF_MAPPABLE. So getFile() on ANY TAR
// entry, valid or not, dereferences nullptr+offset (src/nbl/system/CArchiveLoaderTar.cpp:47). Calling it
// here would make every well-formed input crash identically and hide everything else.
#include "archive_common.h"
#include "nbl/system/CArchiveLoaderTar.h"

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
	// owned by a smart pointer, as ISystem does (src/nbl/system/ISystem.cpp:21)
	auto loader = nbl::core::make_smart_refctd_ptr<nbl::system::CArchiveLoaderTar>(nullptr);
	volatile uint64_t d = nbl_mayhem::walkArchive(*loader, data, size, "input.tar", nullptr, /*readEntries=*/false);
	(void)d;
	return 0;
}
