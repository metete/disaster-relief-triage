from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
from sqlalchemy import create_engine, Column, String, Float, DateTime, ForeignKey
from sqlalchemy.ext.declarative import declarative_base
from sqlalchemy.orm import sessionmaker, relationship
import datetime
import uuid
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from fastapi import Request

# --- 1. VERİTABANI BAĞLANTISI ---
DATABASE_URL = "postgresql://admin:password123@127.0.0.1:5432/disaster_relief" # Şifreni password123 yaptıysan burayı düzeltmeyi unutma!
engine = create_engine(DATABASE_URL)
SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)
Base = declarative_base()

# --- 2. VERİTABANI MODELLERİ (SQL) ---
class UserDB(Base):
    __tablename__ = "users"
    phone_number = Column(String, primary_key=True)
    password = Column(String, nullable=False)
    full_name = Column(String)
    blood_type = Column(String)
    medical_info = Column(String)
    requests = relationship("RequestDB", back_populates="owner")

class RequestDB(Base):
    __tablename__ = "relief_requests"
    id = Column(String, primary_key=True)
    user_id = Column(String, ForeignKey("users.phone_number"))
    category = Column(String)
    description = Column(String)
    latitude = Column(Float)
    longitude = Column(Float)
    status = Column(String, default="Pending")
    urgency_score = Column(Float)
    created_at = Column(DateTime, default=datetime.datetime.utcnow)
    owner = relationship("UserDB", back_populates="requests")

Base.metadata.create_all(bind=engine)

# --- 3. PYDANTIC ŞEMALARI (Gelen/Giden Veri Kontrolü) ---
class UserCreate(BaseModel):
    phone_number: str
    password: str
    full_name: str
    blood_type: str = "Unknown"
    medical_info: str = "None"

class RequestCreate(BaseModel):
    user_id: str
    category: str
    description: str
    latitude: float
    longitude: float

class StatusUpdate(BaseModel):
    status: str

class AdminLogin(BaseModel):
    password: str

app = FastAPI()

@app.exception_handler(RequestValidationError)
async def validation_exception_handler(request: Request, exc: RequestValidationError):
    print("\n🚨🚨🚨 SWIFT'TEN GELEN BOZUK PAKETİN SEBEBİ 🚨🚨🚨")
    print(exc)
    print("🚨🚨🚨🚨🚨🚨🚨🚨🚨🚨🚨🚨🚨🚨🚨🚨🚨🚨🚨🚨🚨🚨🚨🚨\n")
    return JSONResponse(status_code=422, content={"detail": exc.errors()})

# --- 4. ENDPOINT'LER (API Kapıları) ---

## Kullanıcı Kayıt / Giriş (SMART UPDATE EKLENDİ)
@app.post("/users/")
def login_or_register(user: UserCreate):
    db = SessionLocal()
    existing_user = db.query(UserDB).filter(UserDB.phone_number == user.phone_number).first()
    
    if existing_user:
        if existing_user.password != user.password:
            db.close()
            raise HTTPException(status_code=401, detail="Yanlis Sifre!")
            
        # FIX: Sadece giriş yapmakla kalma, veritabanını GÜNCELLE!
        # Not: Login ekranından varsayılan olarak "Unknown" ve "None" gelir. 
        # Sadece Profile ekranından gelen gerçek verileri kaydetmek için filtreliyoruz:
        if user.full_name != "":
            existing_user.full_name = user.full_name
            
        if user.blood_type != "Unknown":
            existing_user.blood_type = user.blood_type
            
        if user.medical_info != "None":
            existing_user.medical_info = user.medical_info
            
        db.commit() # Yeni sağlık bilgilerini veritabanına KALICI olarak yaz!
            
        response_data = {
            "message": "User logged in and profile updated",
            "phone_number": existing_user.phone_number,
            "full_name": existing_user.full_name,
            "blood_type": existing_user.blood_type,
            "medical_info": existing_user.medical_info
        }
        db.close()
        return response_data
    
    # Eğer kullanıcı yoksa yeni kayıt oluştur
    new_user = UserDB(**user.dict())
    db.add(new_user)
    db.commit()
    db.close()
    return {
        "message": "User registered",
        "phone_number": user.phone_number,
        "full_name": user.full_name,
        "blood_type": user.blood_type,
        "medical_info": user.medical_info
    }
# Admin Girişi
@app.post("/admin/login")
def admin_login(data: AdminLogin):
    if data.password == "admin123": 
        return {"message": "Admin yetkisi onaylandi."}
    raise HTTPException(status_code=401, detail="Yetkisiz Giris!")

# Yeni Talep Yarat
@app.post("/requests/")
def create_request(req: RequestCreate):
    db = SessionLocal()
    score = 1.0
    if "blood" in req.description.lower() or "urgent" in req.description.lower():
        score = 8.5
    
    new_entry = RequestDB(
        id=str(uuid.uuid4()),
        user_id=req.user_id,
        category=req.category,
        description=req.description,
        latitude=req.latitude,
        longitude=req.longitude,
        urgency_score=score
    )
    db.add(new_entry)
    db.commit()
    db.refresh(new_entry)
    db.close()
    return new_entry

# TÜM TALEPLERİ GETİR (Admin İçin Sağlık Bilgileriyle Birleştirilmiş)
@app.get("/requests/")
def get_all_requests():
    db = SessionLocal()
    requests = db.query(RequestDB).all()
    
    detailed_results = []
    for req in requests:
        user = req.owner # İlişkisel veritabanı sayesinde kullanıcıyı buluyoruz
        detailed_results.append({
            "id": req.id,
            "user_id": req.user_id,
            "category": req.category,
            "description": req.description,
            "latitude": req.latitude,
            "longitude": req.longitude,
            "status": req.status,
            "urgency_score": req.urgency_score,
            "full_name": user.full_name if user else "Unknown",
            "blood_type": user.blood_type if user else "Unknown",
            "medical_info": user.medical_info if user else "None"
        })
    db.close()
    return detailed_results

# Tek Bir Talebi Getir
@app.get("/requests/{request_id}")
def get_single_request(request_id: str):
    db = SessionLocal()
    req = db.query(RequestDB).filter(RequestDB.id == request_id).first()
    db.close()
    if not req:
        raise HTTPException(status_code=404, detail="Request not found")
    return {"id": req.id, "status": req.status, "category": req.category}

# Kullanıcının Kendi Taleplerini Getir (My Status için)
@app.get("/users/{phone_number}/requests")
def get_user_requests(phone_number: str):
    db = SessionLocal()
    user_requests = db.query(RequestDB).filter(RequestDB.user_id == phone_number).all()
    db.close()
    return user_requests

# Durum Güncelle (Dispatch vb.)
@app.put("/requests/{request_id}/status")
def update_status(request_id: str, update: StatusUpdate):
    db = SessionLocal()
    req = db.query(RequestDB).filter(RequestDB.id == request_id).first()
    if req:
        req.status = update.status
        db.commit()
    db.close()
    return {"status": "updated"}

# Talebi Sil (Resolve)
@app.delete("/requests/{request_id}")
def delete_request(request_id: str):
    db = SessionLocal()
    db.query(RequestDB).filter(RequestDB.id == request_id).delete()
    db.commit()
    db.close()
    return {"status": "deleted"}