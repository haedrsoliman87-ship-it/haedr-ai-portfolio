
export default async function handler(req, res) {
  if (req.method !== "POST") {
    return res.status(405).json({
      error: "الطريقة غير مسموحة"
    });
  }

  return res.status(200).json({
    message: "خادم HAEDR AI يعمل بنجاح",
    status: "جاهز للربط مع Gemini"
  });
}
