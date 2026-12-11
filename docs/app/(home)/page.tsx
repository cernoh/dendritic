import Link from 'next/link';

export default function HomePage() {
  return (
    <div className="flex flex-col justify-center text-center flex-1 px-4">
      <h1 className="text-2xl font-bold mb-4">dendritic</h1>
      <p className="mb-2">
        A dendritic-pattern master flake producing{' '}
        <code>nixosConfigurations.NIXPC</code> (x86_64-linux) and{' '}
        <code>nixosConfigurations.ASAHI</code> (aarch64-linux).
      </p>
      <p>
        Start with the{' '}
        <Link href="/docs/quickstart" className="font-medium underline">
          Quickstart
        </Link>{' '}
        or browse the full{' '}
        <Link href="/docs" className="font-medium underline">
          documentation
        </Link>
        .
      </p>
    </div>
  );
}
