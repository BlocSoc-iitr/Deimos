import { config } from '../config/constants.js';
import { query } from '../config/database.js';
import { logger } from '../utils/logger.js';

const FILTER_COLUMNS = ['circuit', 'framework', 'language', 'platform'];

/**
 * Convert a database row back to the original API response format
 */
function rowToApiFormat(row) {
  const toNumberOrNull = (value) => (value != null ? Number(value) : null);
  const toFloatOrNull = (value) => (value != null ? parseFloat(value) : null);

  const hasMemoryData = [
    row.total_physical_memory,
    row.peak_memory_usage,
    row.peak_memory_load_percentage,
  ].some((value) => value != null);

  const hasCpuData = [row.cpu_time_ms, row.cpu_percent].some((value) => value != null);

  const deviceInfo = {
    platform: row.platform,
    device: row.device,
  };

  if (hasMemoryData) {
    deviceInfo.memory = {
      totalPhysicalMemory: toNumberOrNull(row.total_physical_memory),
      peakMemoryUsage: toNumberOrNull(row.peak_memory_usage),
      peakMemoryLoadInPercentage: toFloatOrNull(row.peak_memory_load_percentage),
    };
  }

  if (hasCpuData) {
    deviceInfo.cpu = {
      cpuTimeMs: toNumberOrNull(row.cpu_time_ms),
      cpuPercent: toFloatOrNull(row.cpu_percent),
    };
  }

  const result = {
    id: row.id.toString(),
    circuit: row.circuit,
    framework: row.framework,
    language: row.language,
    benchmarkVersion: row.benchmark_version,
    inputSize: row.input_size != null ? Number(row.input_size) : undefined,
    provingTimeMiliSeconds: row.proving_time_ms,
    verificationTimeMiliSeconds: row.verification_time_ms,
    proofSize: row.proof_size,
    preprocessingSize: row.preprocessing_size != null ? Number(row.preprocessing_size) : undefined,
    temperatureC: row.temperature_c != null ? parseFloat(row.temperature_c) : undefined,
    sampleCount: row.sample_count != null ? Number(row.sample_count) : undefined,
    timestamp: row.timestamp?.toISOString(),
    createdAt: row.created_at?.toISOString(),
    customInputs: row.custom_inputs || undefined,
    deviceInfo,
  };

  result.deviceInfo.manufacturer = row.manufacturer;
  result.deviceInfo.deviceId = row.device_id;
  result.deviceInfo.systemVersion = row.system_version;

  return result;
}

/**
 * Get filtered and paginated benchmark data
 */
export const getBenchmarks = async (req, res) => {
  try {
    const { page = '1', limit = '10' } = req.query;

    const pageNum = parseInt(page);
    const limitNum = parseInt(limit);

    if (isNaN(pageNum) || pageNum < 1) {
      return res.status(400).json({ error: 'Invalid page number' });
    }

    if (isNaN(limitNum) || limitNum < 1) {
      return res.status(400).json({ error: 'Invalid limit' });
    }

    // Build parameterized query
    const conditions = ['benchmark_version = $1'];
    const params = [config.benchmarkVersion];
    let paramIndex = 2;

    for (const column of FILTER_COLUMNS) {
      const { [column]: value = 'all' } = req.query;
      if (value !== 'all') {
        conditions.push(`${column} = $${paramIndex++}`);
        params.push(value);
      }
    }

    const whereClause = `WHERE ${conditions.join(' AND ')}`;

    const statsResult = await query(
      `SELECT COUNT(*),
         AVG(proving_time_ms) AS proving_time_ms,
         AVG(verification_time_ms) AS verification_time_ms,
         AVG(COALESCE(peak_memory_load_percentage, 0)) AS peak_memory_load_percentage
       FROM benchmarks ${whereClause}`,
      params
    );
    const stats = statsResult.rows[0];
    const totalCount = parseInt(stats.count);

    // Get paginated data
    const offset = (pageNum - 1) * limitNum;
    const dataResult = await query(
      `SELECT * FROM benchmarks ${whereClause} ORDER BY timestamp DESC LIMIT $${paramIndex++} OFFSET $${paramIndex++}`,
      [...params, limitNum, offset]
    );

    const totalPages = Math.ceil(totalCount / limitNum);

    res.json({
      data: dataResult.rows.map(rowToApiFormat),
      pagination: {
        currentPage: pageNum,
        totalPages,
        totalCount,
        limit: limitNum,
        hasNextPage: pageNum < totalPages,
        hasPrevPage: pageNum > 1
      },
      averages: {
        provingTimeMiliSeconds: Number(stats.proving_time_ms),
        verificationTimeMiliSeconds: Number(stats.verification_time_ms),
        peakMemoryLoadInPercentage: Number(stats.peak_memory_load_percentage)
      }
    });
  } catch (error) {
    logger.error('Error fetching benchmarks:', error);
    res.status(500).json({ error: error.message });
  }
};

/**
 * Get unique filter values
 */
export const getFilters = async (req, res) => {
  try {
    const filters = await Promise.all(FILTER_COLUMNS.map(async (column) => {
      const { rows } = await query(`SELECT DISTINCT ${column} FROM benchmarks WHERE benchmark_version = $1 ORDER BY ${column}`, [config.benchmarkVersion]);
      return [`${column}s`, ['all', ...rows.map((row) => row[column])]];
    }));

    res.json({ ...Object.fromEntries(filters), benchmarkVersion: config.benchmarkVersion });
  } catch (error) {
    logger.error('Error fetching filters:', error);
    res.status(500).json({ error: error.message });
  }
};
