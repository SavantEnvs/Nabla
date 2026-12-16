// Shared driver for the Nabla archive-loader harnesses.
// Mirrors ISystem::openFileArchive (src/nbl/system/ISystem.cpp): the untrusted bytes are wrapped in an
// in-memory, read-only IFile (CFileView<CNullAllocator>), handed to the loader's public
// IArchiveLoader::createArchive, then every listed entry is opened with IFileArchive::getFile (which
// decompresses it) and its bytes are touched.
#pragma once
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

#include "nbl/system/IFileArchive.h"
#include "nbl/system/CFileView.h"

namespace nbl_mayhem
{
using namespace nbl;

// Returns a digest of every entry; `out` (optional) receives a listing line per entry.
// readEntries=false lists entries (path, size, offset) without opening them; see fuzz_tar_archive.cpp.
inline uint64_t walkArchive(const system::IArchiveLoader& loader, const uint8_t* data, size_t size, const char* name, FILE* out, bool readEntries = true)
{
	// CFileView<CNullAllocator> maps the caller's buffer and never writes through it (ECF_READ only),
	// but its constructor takes void*; keep a private copy so the input buffer stays const.
	std::vector<uint8_t> buf(data, data + size);
	// ECF_MAPPABLE: an in-memory view is mappable (the TAR loader requires it)
	auto file = core::make_smart_refctd_ptr<system::CFileView<system::CNullAllocator>>(
		system::path(name), core::bitflag<system::IFileBase::E_CREATE_FLAGS>(system::IFile::ECF_READ) | system::IFile::ECF_MAPPABLE,
		system::IFileBase::time_point_t{}, buf.data(), buf.size());
	(void)loader.isALoadableFileFormat(file.get()); // public sniffing API, also run by applications
	auto archive = loader.createArchive(std::move(file), "");
	if (!archive)
		return 0;
	uint64_t digest = 1469598103934665603ull;
	const system::IFileArchive::SFileList list = archive->listAssets();
	const system::IFileArchive::SFileList::span_t entries = list;
	// copy the paths: getFile may refresh the archive's item list
	std::vector<system::path> paths;
	for (const auto& e : entries)
	{
		if (e.allocatorType == system::IFileArchive::EAT_NONE)
			continue;
		if (readEntries)
			paths.push_back(e.pathRelativeToArchive);
		else
		{
			digest = (digest ^ (e.size + 31 * e.offset)) * 1099511628211ull;
			if (out)
				fprintf(out, "%s %zu @%zu\n", e.pathRelativeToArchive.generic_string().c_str(), e.size, e.offset);
		}
	}
	for (const auto& p : paths)
	{
		auto f = archive->getFile(p, system::IFile::ECF_READ, "");
		if (!f)
		{
			if (out)
				fprintf(out, "%s <unreadable>\n", p.generic_string().c_str());
			continue;
		}
		const size_t fsz = f->getSize();
		// read the (decompressed) contents through the public IFile::read, in fixed-size chunks: fsz comes
		// from the archive's headers, so the harness must not allocate it (the library already did, if at all)
		uint8_t chunk[64 * 1024];
		uint64_t h = 1469598103934665603ull;
		size_t offset = 0;
		while (offset < fsz)
		{
			const size_t want = fsz - offset < sizeof(chunk) ? fsz - offset : sizeof(chunk);
			system::IFile::success_t ok;
			f->read(ok, chunk, offset, want);
			const size_t got = ok.getBytesProcessed();
			if (got == 0)
				break;
			for (size_t i = 0; i < got && i < want; i++)
				h = (h ^ chunk[i]) * 1099511628211ull;
			offset += got;
		}
		digest ^= h + fsz;
		if (out)
			fprintf(out, "%s %zu %016llx\n", p.generic_string().c_str(), fsz, (unsigned long long)h);
	}
	return digest;
}
}
