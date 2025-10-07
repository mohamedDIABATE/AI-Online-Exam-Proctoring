$ErrorActionPreference = 'Stop'
$path = 'c:\Users\HP\OneDrive\Desktop\-Artificial-Intelligence-based-Online-Exam-Proctoring-System-master\app.py'

if (-not (Test-Path -LiteralPath $path)) { throw "app.py not found at $path" }

$insert = @'

# --- Begin: Teacher edit and regenerate routes ---
@app.route("/teacher/edit/<int:exam_id>", methods=["GET", "POST"])
def edit_exam(exam_id):
    """Allow teacher to modify questions for an exam: update, add, and remove."""
    authority_id = session.get('authority_id')
    if not authority_id:
        flash("Please log in first!", "warning")
        return redirect(url_for('teacher_login'))

    # Handle POST to save edits
    if request.method == 'POST':
        db = None
        cursor = None
        try:
            db = mysql.connector.connect(**db_config)
            cursor = db.cursor()

            # Verify ownership, fetch exam_title
            cursor.execute(
                """
                SELECT exam_title FROM exam_info
                WHERE exam_id = %s AND authority_id = %s
                """,
                (exam_id, authority_id),
            )
            row = cursor.fetchone()
            if not row:
                flash("Exam not found or unauthorized.", "error")
                return redirect(url_for('teacher_dashboard'))
            exam_title = row[0]

            exam_type = request.form.get('exam-type') or 'subjective'

            # Collect deletions
            delete_ids = []
            for key in ('delete_ids_obj[]', 'delete_ids_subj[]'):
                for qid in request.form.getlist(key):
                    try:
                        delete_ids.append(int(qid))
                    except (TypeError, ValueError):
                        continue

            if delete_ids:
                placeholders = ",".join(["%s"] * len(delete_ids))
                params = delete_ids + [exam_id, authority_id]
                cursor.execute(
                    f"""
                    DELETE FROM exam_questions
                    WHERE question_id IN ({placeholders}) AND exam_id = %s AND authority_id = %s
                    """,
                    params,
                )

            if exam_type == 'objective':
                ids = request.form.getlist('question_id_obj[]')
                texts = request.form.getlist('questions[]')
                marks = request.form.getlist('obj-marks[]')
                options = request.form.getlist('options[]')

                for i, id_str in enumerate(ids or []):
                    try:
                        existing_id = int(id_str) if id_str else None
                    except (TypeError, ValueError):
                        existing_id = None
                    if existing_id and existing_id in delete_ids:
                        continue

                    text = (texts[i] if i < len(texts) else '').strip()
                    try:
                        mark = int(marks[i]) if i < len(marks) and marks[i] else 0
                    except (TypeError, ValueError):
                        mark = 0
                    opts = options[i] if i < len(options) else None

                    filekey = f'upload-image-obj-{i+1}'
                    up = request.files.get(filekey)
                    image_data = up.read() if up and up.filename else None

                    if existing_id:
                        if image_data is not None:
                            cursor.execute(
                                """
                                UPDATE exam_questions
                                SET question_text=%s, marks=%s, options=%s, question_image=%s
                                WHERE question_id=%s AND exam_id=%s AND authority_id=%s
                                """,
                                (text, mark, opts, image_data, existing_id, exam_id, authority_id),
                            )
                        else:
                            cursor.execute(
                                """
                                UPDATE exam_questions
                                SET question_text=%s, marks=%s, options=%s
                                WHERE question_id=%s AND exam_id=%s AND authority_id=%s
                                """,
                                (text, mark, opts, existing_id, exam_id, authority_id),
                            )
                    else:
                        if text or (opts and opts.strip()) or image_data is not None or mark:
                            cursor.execute(
                                """
                                INSERT INTO exam_questions
                                (authority_id, exam_id, exam_title, exam_type, question_text, question_image, marks, options)
                                VALUES (%s, %s, %s, %s, %s, %s, %s, %s)
                                """,
                                (authority_id, exam_id, exam_title, 'objective', text, image_data, mark, opts),
                            )

            else:  # subjective
                ids = request.form.getlist('question_id_subj[]')
                texts = request.form.getlist('subj-questions[]')
                marks = request.form.getlist('subj-marks[]')

                for i, id_str in enumerate(ids or []):
                    try:
                        existing_id = int(id_str) if id_str else None
                    except (TypeError, ValueError):
                        existing_id = None
                    if existing_id and existing_id in delete_ids:
                        continue

                    text = (texts[i] if i < len(texts) else '').strip()
                    try:
                        mark = int(marks[i]) if i < len(marks) and marks[i] else 0
                    except (TypeError, ValueError):
                        mark = 0

                    filekey = f'upload-image-subj-{i+1}'
                    up = request.files.get(filekey)
                    image_data = up.read() if up and up.filename else None

                    if existing_id:
                        if image_data is not None:
                            cursor.execute(
                                """
                                UPDATE exam_questions
                                SET question_text=%s, marks=%s, question_image=%s
                                WHERE question_id=%s AND exam_id=%s AND authority_id=%s
                                """,
                                (text, mark, image_data, existing_id, exam_id, authority_id),
                            )
                        else:
                            cursor.execute(
                                """
                                UPDATE exam_questions
                                SET question_text=%s, marks=%s
                                WHERE question_id=%s AND exam_id=%s AND authority_id=%s
                                """,
                                (text, mark, existing_id, exam_id, authority_id),
                            )
                    else:
                        if text or image_data is not None or mark:
                            cursor.execute(
                                """
                                INSERT INTO exam_questions
                                (authority_id, exam_id, exam_title, exam_type, question_text, question_image, marks)
                                VALUES (%s, %s, %s, %s, %s, %s, %s)
                                """,
                                (authority_id, exam_id, exam_title, 'subjective', text, image_data, mark),
                            )

            db.commit()
            flash("Exam questions updated.", "success")
            return redirect(url_for('show_exam', exam_id=exam_id))
        except mysql.connector.Error as err:
            if db:
                db.rollback()
            flash(f"Error: {err}", "error")
            return redirect(url_for('teacher_dashboard'))
        finally:
            if cursor:
                cursor.close()
            if db and db.is_connected():
                db.close()

    # GET: Render edit UI
    db = None
    cursor = None
    profile_image = None
    fullname = None
    try:
        db = mysql.connector.connect(**db_config)
        cursor = db.cursor(dictionary=True)

        cursor.execute("SELECT fullname FROM exam_authority WHERE authority_id = %s", (authority_id,))
        ainfo = cursor.fetchone()
        fullname = ainfo['fullname'] if ainfo else None

        cursor.execute("SELECT profile_image FROM teacher_profiles WHERE id = %s", (authority_id,))
        pres = cursor.fetchone()
        if pres and pres.get('profile_image'):
            profile_image = base64.b64encode(pres['profile_image']).decode('utf-8')

        cursor.execute(
            """
            SELECT exam_title FROM exam_info
            WHERE exam_id = %s AND authority_id = %s
            """,
            (exam_id, authority_id),
        )
        einfo = cursor.fetchone()
        if not einfo:
            flash("Exam not found!", "error")
            return redirect(url_for('teacher_dashboard'))
        exam_title = einfo['exam_title']

        cursor.execute(
            """
            SELECT question_id, question_text, question_image, marks, options, exam_type
            FROM exam_questions
            WHERE authority_id = %s AND exam_id = %s
            ORDER BY question_id
            """,
            (authority_id, exam_id),
        )
        questions = cursor.fetchall()
        exam_type = questions[0]['exam_type'] if questions else 'subjective'

        for q in questions:
            if q.get('question_image'):
                try:
                    q['question_image'] = base64.b64encode(q['question_image']).decode('utf-8')
                except Exception:
                    q['question_image'] = None

        return render_template(
            'teacher/edit_exam.html',
            exam_id=exam_id,
            exam_title=exam_title,
            exam_type=exam_type,
            questions=questions,
            fullname=fullname,
            profile_image=profile_image,
        )
    except mysql.connector.Error as err:
        flash(f"Error: {err}", "error")
        return redirect(url_for('teacher_dashboard'))
    finally:
        if cursor:
            cursor.close()
        if db and db.is_connected():
            db.close()


@app.route("/teacher/regenerate_link/<int:exam_id>", methods=["POST"])
def regenerate_exam_link(exam_id):
    """Regenerate the student exam link for an exam (invalidates old link)."""
    authority_id = session.get('authority_id')
    if not authority_id:
        return jsonify({'success': False, 'error': 'Unauthorized'}), 401

    db = None
    cursor = None
    try:
        db = mysql.connector.connect(**db_config)
        cursor = db.cursor()

        cursor.execute(
            "SELECT 1 FROM exam_info WHERE exam_id = %s AND authority_id = %s",
            (exam_id, authority_id),
        )
        if not cursor.fetchone():
            return jsonify({'success': False, 'error': 'Exam not found or unauthorized'}), 404

        new_link = str(uuid4())
        cursor.execute(
            "UPDATE exam_info SET exam_link = %s WHERE exam_id = %s AND authority_id = %s",
            (new_link, exam_id, authority_id),
        )
        db.commit()
        return jsonify({'success': True, 'exam_link': new_link})
    except mysql.connector.Error as err:
        if db:
            db.rollback()
        return jsonify({'success': False, 'error': str(err)}), 500
    finally:
        if cursor:
            cursor.close()
        if db and db.is_connected():
            db.close()
# --- End: Teacher edit and regenerate routes ---
'@

Add-Content -LiteralPath $path -Value $insert -Encoding UTF8
