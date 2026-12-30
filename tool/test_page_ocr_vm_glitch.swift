var input: [(UInt, UInt)] = []
var queries: [UInt] = []
var reservations: [Int] = []
var releases: [Int] = []
var reserveSucceeds = false

func fake_vm_region_recurse_64(_ task: mach_port_t, _ address: UnsafeMutablePointer<UInt>,
                              _ size: UnsafeMutablePointer<UInt>, _ depth: UnsafeMutablePointer<natural_t>,
                              _ info: UnsafeMutablePointer<Int32>, _ count: UnsafeMutablePointer<mach_msg_type_number_t>) -> kern_return_t {
  precondition(queries.count <= input.count, "walk did not terminate")
  let index = queries.count
  queries.append(address.pointee)
  guard index < input.count else { return KERN_INVALID_ADDRESS }
  address.pointee = input[index].0
  size.pointee = input[index].1
  return KERN_SUCCESS
}

func fake_mmap(_ address: UnsafeMutableRawPointer?, _ size: Int, _ protection: Int32,
               _ flags: Int32, _ file: Int32, _ offset: off_t) -> UnsafeMutableRawPointer? {
  precondition(protection == PROT_NONE && flags == MAP_ANON | MAP_PRIVATE && file == -1 && offset == 0)
  reservations.append(size >> 20)
  return reserveSucceeds ? UnsafeMutableRawPointer(bitPattern: 4096) : MAP_FAILED
}

@discardableResult
func fake_munmap(_ address: UnsafeMutableRawPointer?, _ size: Int) -> Int32 {
  precondition(address == UnsafeMutableRawPointer(bitPattern: 4096))
  releases.append(size >> 20)
  return 0
}

func check(_ name: String, _ ranges: [(UInt, UInt)], _ expectedQueries: [UInt],
           _ regions: Int, _ mapped: UInt, _ top: UInt, _ gap: UInt, reserve: Bool = false) {
  input = ranges
  queries = []
  reservations = []
  releases = []
  reserveSucceeds = reserve
  let result = Ocr.vmSnapshot(name)
  precondition(queries == expectedQueries, "\(name): \(queries)")
  let metrics = "regions \(regions), mapped \(mapped >> 20) MiB, top \(top >> 20) MiB, largest gap \(gap >> 20) MiB"
  precondition(result.line.contains(metrics), "\(name): \(result.line)")
  precondition(result.gap == gap >> 20 && result.jumbo == reserve, name)
  precondition(reservations == [256, 1024, 4096, 16384], name)
  precondition(releases == (reserve ? reservations : []), name)
}

let m: UInt = 1 << 20
check("empty", [], [0], 0, 0, 0, 0)
check("normal", [(m, m), (2*m, m), (7*m, m)], [0, 2*m, 3*m, 8*m], 3, 3*m, 8*m, 4*m, reserve: true)
check("merged overlap", [(m, 3*m), (2*m, 5*m), (9*m, m)], [0, 4*m, 7*m, 10*m], 3, 7*m, 10*m, 2*m)
check("backwards extension", [(4*m, m), (0, 8*m)], [0, 5*m, 8*m], 2, 4*m, 8*m, 4*m)
check("duplicate", [(m, m), (m, m)], [0, 2*m], 1, m, 2*m, m)
check("contained", [(m, 3*m), (2*m, m)], [0, 4*m], 1, 3*m, 4*m, m)
check("backwards", [(4*m, m), (m, m)], [0, 5*m], 1, m, 5*m, 4*m)
check("zero at cursor", [(m, m), (2*m, 0)], [0, 2*m], 1, m, 2*m, m)
check("zero ahead", [(4*m, 0)], [0], 0, 0, 0, 0)
check("end overflow", [(UInt.max - m, m + 1)], [0], 0, 0, 0, 0)
check("last address", [(UInt.max - m, m)], [0, UInt.max], 1, m, UInt.max, UInt.max - m)
check("overflow after progress", [(0, m), (UInt.max, 1)], [0, m], 1, m, m, 0)
check("overlap sum overflow", [(0, UInt.max - m), (m, UInt.max - m)], [0, UInt.max - m, UInt.max], 2, UInt.max, UInt.max, 0)
print("PASS 13 region walks")
