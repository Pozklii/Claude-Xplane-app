import { createServerClient } from "@supabase/ssr";
import { NextResponse, type NextRequest } from "next/server";

const PROTECTED_PREFIXES = ["/flights", "/log", "/plan", "/stats"];

export async function updateSession(request: NextRequest) {
  let response = NextResponse.next({ request });

  const supabase = createServerClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL!,
    process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!,
    {
      cookies: {
        getAll() {
          return request.cookies.getAll();
        },
        setAll(cookiesToSet) {
          cookiesToSet.forEach(({ name, value }) =>
            request.cookies.set(name, value),
          );
          response = NextResponse.next({ request });
          cookiesToSet.forEach(({ name, value, options }) =>
            response.cookies.set(name, value, options),
          );
        },
      },
    },
  );

  // Do not run any logic between createServerClient and getClaims(): it
  // refreshes an expiring session, and checks its token (usually without
  // asking Supabase: see user.ts), and must run on every request.
  const { data } = await supabase.auth.getClaims();
  const user = data?.claims;

  const { pathname, search, searchParams } = request.nextUrl;

  // An emailed link whose own address isn't on Supabase's list of allowed
  // ones comes back to the front page instead: pass it on to the page that
  // handles it.
  if (
    pathname === "/" &&
    (searchParams.has("code") || searchParams.has("error_code"))
  ) {
    return redirectWithCookies(
      new URL(`/auth/confirm${search}`, request.url),
      response,
    );
  }

  // Whole path segments only: "/log" mustn't also catch "/login".
  const isProtected = PROTECTED_PREFIXES.some(
    (prefix) => pathname === prefix || pathname.startsWith(`${prefix}/`),
  );

  // Signed in, the Flight Map is home: the bare landing page sends you
  // there. (With a query, e.g. a background preview like ?bg=golden, the
  // landing page still shows.)
  if (pathname === "/" && user && !search) {
    return redirectWithCookies(new URL("/flights", request.url), response);
  }

  if (isProtected && !user) {
    const loginUrl = new URL("/login", request.url);
    loginUrl.searchParams.set("next", `${pathname}${search}`);
    return NextResponse.redirect(loginUrl);
  }

  return response;
}

// A redirect carrying over any cookies the session refresh set, so a
// refreshed token isn't lost on the way.
function redirectWithCookies(url: URL, from: NextResponse) {
  const redirect = NextResponse.redirect(url);
  for (const cookie of from.cookies.getAll()) redirect.cookies.set(cookie);
  return redirect;
}
