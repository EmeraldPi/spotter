import Foundation
import SpotterModels
import zlib

/// Stream-inflates gzip files with the SDK's system zlib, so a 300 MB guide never sits in memory.
public enum GzipInflater {
    private static let chunkSize = 64 * 1024

    /// True when the file starts with the gzip magic bytes `1F 8B`.
    public static func isGzip(fileURL: URL) throws -> Bool {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        let head = try handle.read(upToCount: 2) ?? Data()
        return head.count == 2 && head[head.startIndex] == 0x1F && head[head.startIndex + 1] == 0x8B
    }

    /// Inflates `fileURL` (one or more concatenated gzip members) into `destination`.
    /// zlib verifies headers, CRC32 and ISIZE; any failure throws `SourceProblem.guideUnreadable`.
    public static func inflate(fileURL: URL, to destination: URL) throws {
        let input: FileHandle
        do { input = try FileHandle(forReadingFrom: fileURL) } catch { throw SourceProblem.guideUnreadable }
        defer { try? input.close() }

        guard FileManager.default.createFile(atPath: destination.path(percentEncoded: false), contents: nil),
              let output = try? FileHandle(forWritingTo: destination)
        else { throw SourceProblem.guideUnreadable }
        defer { try? output.close() }

        var stream = z_stream()
        guard inflateInit2_(&stream, MAX_WBITS + 16, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw SourceProblem.guideUnreadable
        }
        defer { inflateEnd(&stream) }

        let outBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
        defer { outBuffer.deallocate() }

        var memberOpen = false
        var membersFinished = 0

        while true {
            let chunk: Data
            do { chunk = try input.read(upToCount: chunkSize) ?? Data() } catch { throw SourceProblem.guideUnreadable }
            if chunk.isEmpty { break }
            var bytes = [UInt8](chunk)
            try bytes.withUnsafeMutableBufferPointer { buffer in
                stream.next_in = buffer.baseAddress
                stream.avail_in = UInt32(buffer.count)
                memberOpen = true
                while stream.avail_in > 0 {
                    var status: Int32
                    repeat {
                        stream.next_out = outBuffer
                        stream.avail_out = UInt32(chunkSize)
                        status = zlib.inflate(&stream, Z_NO_FLUSH)
                        guard status == Z_OK || status == Z_STREAM_END || status == Z_BUF_ERROR else {
                            throw SourceProblem.guideUnreadable
                        }
                        let produced = chunkSize - Int(stream.avail_out)
                        if produced > 0 {
                            do { try output.write(contentsOf: Data(bytes: outBuffer, count: produced)) } catch {
                                throw SourceProblem.guideUnreadable
                            }
                        }
                        if status == Z_STREAM_END {
                            membersFinished += 1
                            memberOpen = false
                            guard inflateReset(&stream) == Z_OK else { throw SourceProblem.guideUnreadable }
                            if stream.avail_in > 0 { memberOpen = true }
                            break
                        }
                        if status == Z_BUF_ERROR && produced == 0 { break }
                    } while stream.avail_out == 0
                }
            }
        }
        // Empty input, or the last member was cut short.
        if memberOpen || membersFinished == 0 { throw SourceProblem.guideUnreadable }
    }
}
