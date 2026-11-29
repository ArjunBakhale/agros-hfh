import {
  SQSClient,
  SendMessageCommand,
  ReceiveMessageCommand,
  DeleteMessageCommand,
} from "@aws-sdk/client-sqs";
import { workerConfig } from "@agros/config";
import { connect } from "@agros/database";
import { log } from "@agros/logging";
import { setTimeout as delay } from "node:timers/promises";
import { writeFile } from "node:fs/promises";
import { publishPending, processCompletion } from "./handler.ts";
import { reportCallCounts } from "./metrics.ts";
let nextMetrics = 0;
const c = workerConfig();
const { db, close } = connect(c.DATABASE_URL);
const sqs = new SQSClient({ region: c.AWS_REGION, endpoint: c.SQS_ENDPOINT });
const QueueUrl = c.QUEUE_URL;
let running = true;
process.once("SIGTERM", () => {
  running = false;
});
while (running) {
  try {
    if (Date.now() >= nextMetrics) {
      await reportCallCounts(db);
      nextMetrics = Date.now() + 60000;
    }
    await publishPending(db, async (body) => {
      await sqs.send(new SendMessageCommand({ QueueUrl, MessageBody: body }));
    });
    const response = await sqs.send(
      new ReceiveMessageCommand({
        QueueUrl,
        WaitTimeSeconds: 5,
        MaxNumberOfMessages: 10,
      }),
    );
    for (const message of response.Messages ?? []) {
      try {
        await processCompletion(db, message.Body ?? "");
        await sqs.send(
          new DeleteMessageCommand({
            QueueUrl,
            ReceiptHandle: message.ReceiptHandle,
          }),
        );
      } catch {
        log("worker.message_failure", {}, "error");
      }
    }
    await writeFile("/tmp/worker-heartbeat", String(Date.now()));
  } catch {
    log("worker.loop_failure", {}, "error");
    await delay(2000);
  }
}
await close();
sqs.destroy();
