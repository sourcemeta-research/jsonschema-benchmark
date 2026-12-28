import fs from 'fs';
import { performance } from 'perf_hooks';
import { Validator } from 'ata-validator';

const WARMUP_ITERATIONS = 100;
const MAX_WARMUP_TIME = 1e9 * 10; // 10 seconds

function readJSONFile(filePath) {
  try {
    const fileContent = fs.readFileSync(filePath, 'utf8');
    return JSON.parse(fileContent);
  } catch (error) {
    process.exit(1);
  }
}

function readLines(filePath) {
  return fs.readFileSync(filePath, 'utf8').split('\n').filter((line) => line.length > 0);
}

function validateAll(instances, validator) {
  let failed = false;
  for (const instance of instances) {
    if (!validator(instance)) {
      failed = true;
    }
  }

  return failed;
}

async function validateSchema(schemaPath, instancePath) {
  const schema = readJSONFile(schemaPath);

  // `default` is an annotation, but ata fills it into instances unless told not to.
  // ata compiles lazily, so most of its compile time lands in the cold run.
  const compileStart = performance.now();
  const validator = new Validator(schema, { useDefaults: false });
  const validate = (instance) => validator.isValidObject(instance);
  const compileEnd = performance.now();
  const compileDurationNs = (compileEnd - compileStart) * 1e6;

  const lines = readLines(instancePath);

  const parseStart = performance.now();
  const instances = lines.map((line) => JSON.parse(line));
  const parseEnd = performance.now();
  const parseDurationNs = (parseEnd - parseStart) * 1e6;

  const coldStartTime = performance.now();
  const failed = validateAll(instances, validate);
  const coldEndTime = performance.now();
  const coldDurationNs = (coldEndTime - coldStartTime) * 1e6;
  if (failed) {
    process.exit(1);
  }

  const iterations = Math.ceil(MAX_WARMUP_TIME / coldDurationNs);
  for (let i = 0; i < Math.min(iterations, WARMUP_ITERATIONS); i++) {
    if (validateAll(instances, validate)) {
      process.exit(1);
    }
  }

  const warmStartTime = performance.now();
  const warmFailed = validateAll(instances, validate);
  const warmEndTime = performance.now();
  const warmDurationNs = (warmEndTime - warmStartTime) * 1e6;
  if (warmFailed) {
    process.exit(1);
  }

  console.log(coldDurationNs.toFixed(0) + ',' + warmDurationNs.toFixed(0) + ',' + compileDurationNs.toFixed(0) + ',' + parseDurationNs.toFixed(0));
}

if (process.argv.length !== 4) {
  process.exit(1);
}

const schemaPath = process.argv[2];
const instancePath = process.argv[3];

await validateSchema(schemaPath, instancePath);
