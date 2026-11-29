import type { ReactNode } from "react";
export default function Layout({ children }: { children: ReactNode }) {
  return (
    <html lang="en">
      <body
        style={{
          maxWidth: 800,
          margin: "3rem auto",
          fontFamily: "system-ui",
          padding: "0 1rem",
        }}
      >
        <header>
          <strong>NON-PRODUCTION / SYNTHETIC DATA</strong>
          <nav>
            <a href="/">Status</a> · <a href="/calls">Calls</a>
          </nav>
        </header>
        <main>{children}</main>
      </body>
    </html>
  );
}
