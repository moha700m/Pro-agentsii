import "server-only";
import { getDb } from "@agentsii/db";

export const db = () => getDb();
