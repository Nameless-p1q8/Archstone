// KYTY_EMPTY_HANDED (empty_handed, 1 with the weave, 0 without; live): a write fault gives its processor away for one of the two
// locks that are asked for again and again with neither of them, nor the table of mapped memory, in its hand.
// Ported from DevList1454/KytyPS5 (GPL-2.0, commits b7269b1e, d130178).
#include "graphics/host_gpu/renderer/cache/bufferCache.h"
#include "graphics/host_gpu/renderer/cache/gpuResourceManager.h"
#include "graphics/host_gpu/renderer/cache/textureCache.h"

#include "kernel/memory.h"

#include "live-counters.h"
#include "live-switch.h"

#include <atomic>
#include <immintrin.h>
#include <mutex>
#include <shared_mutex>

extern "C" {
extern volatile std::atomic<uint32_t> kyty_local_write_window_handoff_mode; // (textureCache.cpp)
}

namespace Libs::Graphics {
namespace {

constexpr uint32_t Pauses = 512; // (TrackingSpinLock::lock's: so long it asks without giving way)
constexpr uint32_t Rounds = 64;  // (begun again so often; then as without the switch, so that it ends)

template <typename Lock>
[[nodiscard]] bool TakeSoon(Lock& lock) noexcept {
	for (uint32_t pauses = 0; !lock.try_lock(); ++pauses) {
		if (lock.OwnedByCurrentThread()) lock.lock();
		if (pauses == Pauses) return false;
		_mm_pause();
	}
	return true;
}

} // namespace

WindowAnswer MemoryTracker::WriteWindowSoon(uint64_t fault, uint64_t begin, uint64_t size, std::unique_lock<TextureCacheLock>& images,
                                            const TrackingSpinLock*& held) noexcept {
	CheckNotInUploadCallback();
	if (!GuestRange {begin, size}.Valid() || size <= TRACKER_PAGE_SIZE || begin % TRACKER_PAGE_SIZE || size % TRACKER_PAGE_SIZE ||
	    fault < begin || fault - begin >= size || begin / TRACKER_REGION_SIZE != (begin + size - 1) / TRACKER_REGION_SIZE)
		return WindowAnswer::No;
	auto* const manager = m_regions[begin / TRACKER_REGION_SIZE].load(std::memory_order_acquire);
	if (manager == nullptr) return WindowAnswer::No;
	if (!TakeSoon(manager->lock)) {
		held = &manager->lock;
		return WindowAnswer::Held;
	}
	const std::scoped_lock lock(std::adopt_lock, manager->lock);
	images.unlock();
	if (manager->IsModified<DirtySource::Gpu>(begin - manager->GetCpuAddr(), size)) return WindowAnswer::No;
	manager->ChangeState<DirtySource::Cpu, true>(begin, size);
	LiveCounters::Add(LiveCounters::WindowPages, size / TRACKER_PAGE_SIZE);
	LiveCounters::AddGranule(begin, LiveCounters::GWindowPages, size / TRACKER_PAGE_SIZE);
	return WindowAnswer::Yes;
}

WindowAnswer BufferCache::WriteWindowSoon(uint64_t fault, uint64_t begin, uint64_t size, const TrackingSpinLock*& held) {
	if (!GuestRange {begin, size}.Valid()) return WindowAnswer::No;
	if (!TakeSoon(m_texture_cache.m_lock)) return WindowAnswer::Held;
	std::unique_lock lock(m_texture_cache.m_lock, std::adopt_lock);
	const auto       images = m_texture_cache.FindImagesInRegion(begin, size, true);
	if (!images.empty() && !m_texture_cache.WriteWindowPassesImages(images, begin, size)) return WindowAnswer::No;
	if (m_texture_cache.HasPendingDownload(begin, size)) return WindowAnswer::No;
	if (!images.empty()) m_texture_cache.NoteWriteWindowImages(images, begin, size);
	return m_memory_tracker.WriteWindowSoon(fault, begin, size, lock, held);
}

bool BufferCache::WindowsLetGo() const noexcept {
	return kyty_local_write_window_handoff_mode.load(std::memory_order_relaxed) != 0 && !m_texture_cache.m_lock.SharedMode();
}

void BufferCache::GiveWayToImages() const noexcept {
	m_texture_cache.m_lock.GiveWay();
}

WindowAnswer GpuResourceManager::WriteWindowSoon(uint64_t fault, uint64_t window_begin, uint64_t window_size, const TrackingSpinLock*& held) {
	GuestRange selected {};
	uint64_t   mapping_epoch;
	{
		std::shared_lock mapped_lock(m_mapped_ranges_mutex);
		mapping_epoch = m_mapping_epoch;
		m_mapped_ranges.ForEachIntersection(window_begin, window_size, [&](RangeSet::Range range) {
			if (fault >= range.address && fault - range.address < range.size) {
				const auto begin = (range.address + TRACKER_PAGE_SIZE - 1) & ~(TRACKER_PAGE_SIZE - 1);
				const auto end   = (range.address + range.size) & ~(TRACKER_PAGE_SIZE - 1);
				if (begin < end) selected = {begin, end - begin};
			}
		});
	}
	if (selected.size <= TRACKER_PAGE_SIZE || fault < selected.address || fault - selected.address >= selected.size ||
	    !LibKernel::Memory::IsUniqueGuestBackingRange(selected.address, selected.size))
		return WindowAnswer::No;
	std::shared_lock mapped_lock(m_mapped_ranges_mutex);
	if (mapping_epoch != m_mapping_epoch || !m_mapped_ranges.Contains(selected.address, selected.size)) return WindowAnswer::No;
	return m_buffer_cache.WriteWindowSoon(fault, selected.address, selected.size, held);
}

bool GpuResourceManager::WriteWindow(uint64_t fault, uint64_t window_begin, uint64_t window_size) {
	static auto& on = LiveSwitch::FindBase("empty_handed");
	if (on.load(std::memory_order_relaxed) != 0 && m_buffer_cache.WindowsLetGo()) {
		for (uint32_t round = 0; round < Rounds; ++round) {
			const TrackingSpinLock* held   = nullptr;
			const auto              answer = WriteWindowSoon(fault, window_begin, window_size, held);
			if (answer != WindowAnswer::Held) return answer == WindowAnswer::Yes;
			LiveCounters::Add(LiveCounters::WindowLetGo);
			if (held != nullptr) held->GiveWay();
			else m_buffer_cache.GiveWayToImages();
		}
		LiveCounters::Add(LiveCounters::WindowLetGoOut);
	}
	return TryInvalidateCpuWriteWindow(fault, window_begin, window_size);
}

} // namespace Libs::Graphics
