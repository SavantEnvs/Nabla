// Functional oracle tool (not a fuzz target): `archive_list zip|tar <file>` opens the archive with
// Nabla's loader and prints "<path> <size> <fnv1a64 of decompressed bytes>" per ZIP/GZIP entry and
// "<path> <size> @<offset>" per TAR entry (TAR entries are not opened, see fuzz_tar_archive.cpp).
#include "archive_common.h"
#include "nbl/system/CArchiveLoaderZip.h"
#include "nbl/system/CArchiveLoaderTar.h"
#include <fstream>
#include <iterator>

int main(int argc, char** argv)
{
	if (argc != 3)
	{
		fprintf(stderr, "usage: %s zip|tar <file>\n", argv[0]);
		return 2;
	}
	std::ifstream in(argv[2], std::ios::binary);
	if (!in)
		return 2;
	std::vector<uint8_t> data((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
	uint64_t d;
	if (!strcmp(argv[1], "zip"))
	{
		auto l = nbl::core::make_smart_refctd_ptr<nbl::system::CArchiveLoaderZip>(nullptr);
		d = nbl_mayhem::walkArchive(*l, data.data(), data.size(), argv[2], stdout);
	}
	else
	{
		auto l = nbl::core::make_smart_refctd_ptr<nbl::system::CArchiveLoaderTar>(nullptr);
		d = nbl_mayhem::walkArchive(*l, data.data(), data.size(), argv[2], stdout, /*readEntries=*/false);
	}
	printf("digest %016llx\n", (unsigned long long)d);
	return d ? 0 : 1;
}
