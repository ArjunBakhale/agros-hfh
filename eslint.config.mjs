import ts from "typescript-eslint";
export default ts.config(
  { ignores: ["**/.next/**", "**/next-env.d.ts", "**/drizzle/**"] },
  ...ts.configs.recommended,
);
