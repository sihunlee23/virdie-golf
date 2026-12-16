// 안내·오류 카드
export default function Message({ title, children, loading }) {
  return (
    <section className="card message">
      {loading && <div className="spinner" aria-hidden />}
      <h2>{title}</h2>
      {children && <p>{children}</p>}
    </section>
  );
}
